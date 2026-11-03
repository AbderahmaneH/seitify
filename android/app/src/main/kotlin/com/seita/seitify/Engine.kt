package com.seita.seitify

import android.content.Context
import android.net.ConnectivityManager
import android.util.Log
import com.yausername.ffmpeg.FFmpeg
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLException
import com.yausername.youtubedl_android.YoutubeDLRequest
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import kotlin.concurrent.thread

/** Thin wrapper around yt-dlp, which does all extraction, downloading and the search fallback. */
object Engine {
    private const val DAY_MS = 24 * 60 * 60 * 1000L
    private const val RETRY_MS = 10 * 60 * 1000L
    private const val UPDATE_WAIT_MS = 20 * 1000L
    private const val ATTEMPTS = 3
    private const val UPDATED = "updated"
    private const val CHANNEL = "channel"
    private const val ATTEMPT_DELAY_MS = 1500L
    private const val INFO_KEEP_MS = 60 * 60 * 1000L
    private const val SMALLEST_VIDEO = "worst[ext=mp4]/worst"

    /**
     * One request instead of three, with no JavaScript to solve. Other clients also return links
     * that stay locked for the length of a pre-roll ad, which yt-dlp then sleeps through.
     */
    private const val FAST_YOUTUBE = "youtube:player_client=visionos;player_skip=configs"

    private val lock = Mutex()
    private var ready = false
    private var lastAttempt = 0L
    private var updater: Thread? = null

    /**
     * Unpacks python and ffmpeg on first run, then keeps yt-dlp current. Callers wait for this
     * on purpose: the build bundled in the library is too old for YouTube and gets 403s.
     */
    suspend fun ensureReady(context: Context) = lock.withLock {
        val app = context.applicationContext
        if (!ready) {
            YoutubeDL.getInstance().init(app)
            FFmpeg.getInstance().init(app)
            ready = true
        }
        refresh(app)
    }

    private fun refresh(app: Context) {
        val now = System.currentTimeMillis()
        val updated = prefs(app).getLong(UPDATED, 0)
        if (now - updated < DAY_MS) return
        // Until the first success yt-dlp cannot read YouTube at all, so that one is worth waiting
        // for and retrying at once. Later updates happen behind a copy that still works.
        val first = updated == 0L
        val wait = if (first) 0L else RETRY_MS
        if (now - lastAttempt < wait || updater?.isAlive == true) return
        lastAttempt = now
        updater = thread {
            try {
                update(app)
            } catch (e: Exception) {
                Log.w("Engine", "yt-dlp update failed: ${e.message}", e.cause)
            }
        }
        // The library's download has no timeout, and everything waits on this lock.
        if (first) updater?.join(UPDATE_WAIT_MS)
    }

    private fun prefs(app: Context) = app.getSharedPreferences("engine", Context.MODE_PRIVATE)

    fun version(context: Context): String =
        YoutubeDL.getInstance().version(context.applicationContext) ?: "bundled"

    /** Nightly builds get site fixes days sooner, and break a little more often. */
    fun setChannel(context: Context, channel: String) {
        val prefs = prefs(context.applicationContext)
        if (prefs.getString(CHANNEL, "stable") == channel) return
        // Clearing the date makes the next lookup fetch the other channel straight away.
        prefs.edit().putString(CHANNEL, channel).putLong(UPDATED, 0).apply()
    }

    fun update(context: Context): String {
        val app = context.applicationContext
        val channel = when (prefs(app).getString(CHANNEL, "stable")) {
            "nightly" -> YoutubeDL.UpdateChannel.NIGHTLY
            else -> YoutubeDL.UpdateChannel.STABLE
        }
        val status = YoutubeDL.getInstance().updateYoutubeDL(app, channel)
        prefs(app).edit().putLong(UPDATED, System.currentTimeMillis()).apply()
        return status?.name ?: "UNKNOWN"
    }

    fun isMetered(context: Context): Boolean =
        context.getSystemService(ConnectivityManager::class.java).isActiveNetworkMetered

    fun isOnline(context: Context): Boolean =
        context.getSystemService(ConnectivityManager::class.java).activeNetwork != null

    /**
     * Shared by every call: the cache keeps the solved YouTube player between runs. Turn off
     * [fast] to fall back to yt-dlp's own choice of client if YouTube closes the fast one.
     */
    fun request(
        context: Context,
        url: String,
        fast: Boolean = true,
        access: SiteAccess = SiteAccess(),
    ): YoutubeDLRequest =
        YoutubeDLRequest(url)
            .addOption("--no-warnings")
            .addOption("--socket-timeout", "15")
            .addOption("--cache-dir", File(context.cacheDir, "yt-dlp").absolutePath)
            .apply { if (fast) addOption("--extractor-args", FAST_YOUTUBE) }
            .let(access::applyTo)

    /**
     * Audio-only streams come first, which is what keeps data use low. Some sites only offer
     * video with sound in it, so the smallest of those is the last resort.
     */
    private fun audioSelector(quality: String) = when (quality) {
        "saver" -> "bestaudio[abr<=56]/worstaudio/$SMALLEST_VIDEO"
        "high" -> "bestaudio/$SMALLEST_VIDEO"
        else -> "bestaudio[abr<=135]/bestaudio/$SMALLEST_VIDEO"
    }

    /** Finds a directly playable audio URL for a page. */
    fun resolve(
        context: Context,
        url: String,
        quality: String,
        access: SiteAccess = SiteAccess(),
    ): Map<String, Any?> {
        val json = JSONObject(
            dump { fast ->
                request(context, url, fast, access)
                    .addOption("--no-playlist")
                    .addOption("--skip-download")
                    .addOption("-f", audioSelector(quality))
            }
        )
        return mapOf(
            "url" to json.getString("url"),
            "title" to json.optString("title"),
            "artist" to artistOf(json),
            "duration" to json.optDouble("duration", 0.0),
            "thumbnail" to json.optString("thumbnail"),
            "abr" to json.optDouble("abr", 0.0),
            "acodec" to json.optString("acodec"),
            "availableAt" to json.optLong("available_at"),
            "headers" to headersOf(json),
        )
    }

    /**
     * Everything the link sheet shows, and nothing is downloaded. The full result is kept in a
     * file so the download can use it and skip reading the page again.
     */
    fun probe(context: Context, url: String, access: SiteAccess = SiteAccess()): Map<String, Any?> {
        val raw = dump { fast ->
            request(context, url, fast, access)
                .addOption("--flat-playlist")
                .addOption("--no-playlist")
                .addOption("--skip-download")
                .addOption("--ignore-no-formats-error")
        }
        val json = JSONObject(raw)
        val youtube = json.optString("extractor_key") == "Youtube"
        val videoId = if (youtube) json.optString("id") else ""
        val entries = json.optJSONArray("entries")
        val formats = json.optJSONArray("formats") ?: JSONArray()
        val usable = (0 until formats.length()).map { formats.getJSONObject(it) }
            .filterNot { isPreview(it) }
        return mapOf(
            "videoId" to videoId,
            "title" to json.optString("title"),
            "artist" to artistOf(json),
            "duration" to json.optDouble("duration", 0.0),
            // The address yt-dlp picks for YouTube is a guess that is missing on older videos.
            "thumbnail" to when {
                videoId.isNotEmpty() -> "https://i.ytimg.com/vi/$videoId/hqdefault.jpg"
                else -> json.optString("thumbnail").ifEmpty { lastThumbnail(json) }
            },
            "site" to json.optString("extractor_key"),
            "count" to (entries?.length() ?: 1),
            "live" to (json.optString("live_status") in LIVE),
            "protected" to (usable.isNotEmpty() && usable.all { it.optBoolean("has_drm") }),
            "formats" to usable.filterNot { it.optBoolean("has_drm") }.map(::formatOf),
            "infoFile" to if (entries == null) keepInfo(context, url, raw) else "",
        )
    }

    /**
     * One stream with both picture and sound, for watching inside the app. The player cannot join a
     * separate picture and sound the way a download can, so a site that only has those is played
     * through an HLS stream if it offers one. YouTube is not handled here: Dart builds a DASH
     * manifest for it, which allows higher quality.
     */
    fun resolveVideo(context: Context, url: String, height: Int, access: SiteAccess): Map<String, Any?> {
        val json = JSONObject(
            dump { fast ->
                request(context, url, fast, access)
                    .addOption("--no-playlist")
                    .addOption("--skip-download")
                    .addOption("-f", "b[height<=$height][vcodec!=none]/b[vcodec!=none]/b")
            }
        )
        val youtube = json.optString("extractor_key") == "Youtube"
        return mapOf(
            "url" to json.getString("url"),
            "protocol" to json.optString("protocol"),
            "title" to json.optString("title"),
            "artist" to artistOf(json),
            "duration" to json.optDouble("duration", 0.0),
            "thumbnail" to if (youtube) "https://i.ytimg.com/vi/${json.optString("id")}/hqdefault.jpg"
            else json.optString("thumbnail").ifEmpty { lastThumbnail(json) },
            "width" to json.optInt("width", 0),
            "height" to json.optInt("height", 0),
            "headers" to headersOf(json),
        )
    }

    /** Storyboards are the small seek-bar pictures, which are not something to save. */
    private fun isPreview(format: JSONObject) =
        format.optString("protocol") == "mhtml" || format.optString("format_note") == "storyboard"

    private fun formatOf(format: JSONObject): Map<String, Any?> {
        val protocol = format.optString("protocol")
        return mapOf(
            "id" to format.optString("format_id"),
            "ext" to format.optString("ext"),
            "vcodec" to textOf(format, "vcodec"),
            "acodec" to textOf(format, "acodec"),
            "height" to format.optInt("height", 0),
            "tbr" to format.optDouble("tbr", 0.0).let { if (it.isNaN()) 0.0 else it },
            "size" to format.optLong("filesize", format.optLong("filesize_approx", 0)),
            "direct" to protocol.startsWith("http"),
        )
    }

    /** A missing codec comes back from JSON as the word "null", which reads like a real value. */
    private fun textOf(json: JSONObject, key: String) =
        if (json.isNull(key)) "" else json.optString(key)

    private fun keepInfo(context: Context, url: String, raw: String): String {
        val dir = File(context.cacheDir, "info").apply { mkdirs() }
        val now = System.currentTimeMillis()
        dir.listFiles()?.filter { now - it.lastModified() > INFO_KEEP_MS }?.forEach { it.delete() }
        return File(dir, "${url.hashCode()}.json").apply { writeText(raw) }.absolutePath
    }

    /** Used only when the fast Dart search fails. */
    fun search(context: Context, query: String, limit: Int) = flatList(context, "ytsearch$limit:$query")

    /** YouTube's automatic mix for a video, which is what "Start radio" plays. */
    fun radio(context: Context, id: String) =
        flatList(context, "https://www.youtube.com/watch?v=$id&list=RD$id")

    private fun flatList(context: Context, target: String): List<Map<String, Any?>> {
        val json = JSONObject(
            dump { fast ->
                request(context, target, fast)
                    .addOption("--flat-playlist")
                    .addOption("--yes-playlist")
                    .addOption("--skip-download")
                    .addOption("--playlist-end", "30")
            }
        )
        val entries = json.optJSONArray("entries") ?: JSONArray()
        return (0 until entries.length()).map { i ->
            val e = entries.getJSONObject(i)
            mapOf(
                "id" to e.optString("id"),
                "title" to e.optString("title"),
                "artist" to artistOf(e),
                "duration" to e.optDouble("duration", 0.0),
                "thumbnail" to lastThumbnail(e),
            )
        }
    }

    /**
     * YouTube sometimes drops a connection or returns no formats for one attempt, so try again.
     * The last attempt drops the fast client in case that is the part that stopped working.
     */
    private fun dump(build: (fast: Boolean) -> YoutubeDLRequest): String {
        var attempt = 1
        while (true) {
            try {
                val request = build(attempt < ATTEMPTS).addOption("-J")
                return YoutubeDL.getInstance().execute(request).out
            } catch (e: YoutubeDLException) {
                Log.w("Engine", "Attempt $attempt failed: ${e.message?.takeLast(400)}")
                val hopeless = HOPELESS.any { it in e.message.orEmpty() }
                if (hopeless || attempt == ATTEMPTS) throw e
                attempt++
                Thread.sleep(ATTEMPT_DELAY_MS)
            }
        }
    }

    private fun artistOf(json: JSONObject): String =
        json.optString("artist").ifEmpty {
            json.optString("uploader").ifEmpty { json.optString("channel") }
        }.removeSuffix(" - Topic")

    private fun lastThumbnail(json: JSONObject): String {
        val list = json.optJSONArray("thumbnails") ?: return ""
        return if (list.length() == 0) "" else list.getJSONObject(list.length() - 1).optString("url")
    }

    private fun headersOf(json: JSONObject): Map<String, String> {
        val headers = json.optJSONObject("http_headers") ?: return emptyMap()
        return headers.keys().asSequence().associateWith { headers.getString(it) }
    }

    private val LIVE = setOf("is_live", "is_upcoming")

    /** Trying again cannot help these, and each try costs seconds of the user's time. */
    private val HOPELESS = listOf("Unsupported URL", "only works when logged-in")
}
