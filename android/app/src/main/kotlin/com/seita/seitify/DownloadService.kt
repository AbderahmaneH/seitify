package com.seita.seitify

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.IBinder
import android.provider.MediaStore
import android.util.Log
import android.webkit.MimeTypeMap
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import java.io.File
import java.util.UUID

class DownloadJob(
    val id: String,
    val url: String,
    val kind: String,
    val label: String,
    val quality: Int,
    val selector: String,
    val convert: String,
    val playlist: Boolean,
    val title: String,
    val thumbnail: String,
    val infoFile: String,
    val access: SiteAccess = SiteAccess(),
) {
    @Volatile var status = "queued"
    @Volatile var progress = 0f
    @Volatile var stage = ""
    @Volatile var error: String? = null
    @Volatile var saved = 0

    val isVideo get() = kind == "mp4" || kind == "video"

    fun toMap() = mapOf(
        "id" to id, "url" to url, "kind" to kind, "label" to label, "title" to title,
        "thumbnail" to thumbnail, "status" to status, "progress" to progress.toDouble(),
        "stage" to stage, "error" to error, "saved" to saved,
    )
}

/** The download queue. It outlives the UI so a download keeps going after leaving the app. */
object Downloads {
    private val jobs = linkedMapOf<String, DownloadJob>()
    var listener: ((List<Map<String, Any?>>) -> Unit)? = null

    @Synchronized fun snapshot() = jobs.values.map { it.toMap() }

    fun changed() = listener?.invoke(snapshot())

    fun enqueue(context: Context, job: DownloadJob) {
        synchronized(this) { jobs[job.id] = job }
        changed()
        context.startForegroundService(Intent(context, DownloadService::class.java))
    }

    @Synchronized fun next(): DownloadJob? = jobs.values.firstOrNull { it.status == "queued" }

    fun cancel(id: String) {
        val job = synchronized(this) { jobs[id] } ?: return
        if (job.status == "running") {
            YoutubeDL.getInstance().destroyProcessById(id)
        } else if (job.status == "queued") {
            job.status = "canceled"
            changed()
        }
    }

    fun clear(id: String) {
        synchronized(this) { jobs.remove(id) }
        changed()
    }
}

class DownloadService : Service() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val notes by lazy { getSystemService(NotificationManager::class.java) }
    private var running = false
    private var lastStart = 0
    private var lastNote = 0L

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        notes.createNotificationChannel(
            NotificationChannel(CHANNEL, "Downloads", NotificationManager.IMPORTANCE_LOW)
        )
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        startForeground(
            NOTE_ID, note("Preparing download", "", -1), ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
        )
        synchronized(this) {
            lastStart = startId
            if (!running) {
                running = true
                scope.launch { drain() }
            }
        }
        return START_NOT_STICKY
    }

    private suspend fun drain() {
        Engine.ensureReady(this)
        while (true) {
            val job = synchronized(this) {
                Downloads.next().also { if (it == null) running = false }
            } ?: break
            run(job)
        }
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf(lastStart)
    }

    private fun run(job: DownloadJob) {
        job.status = "running"
        Downloads.changed()
        val dir = File(cacheDir, "dl/${job.id}").apply { deleteRecursively(); mkdirs() }
        try {
            fetch(job, dir)
            val files = dir.walkTopDown().filter { it.isFile && isResult(it, job) }.toList()
            if (files.isEmpty()) throw IllegalStateException("The site gave no usable file")
            job.stage = "Saving"
            Downloads.changed()
            files.forEach { publish(it, job.isVideo) }
            job.saved = files.size
            job.status = "done"
            finished(job, "Saved to your library")
        } catch (e: YoutubeDL.CanceledException) {
            job.status = "canceled"
        } catch (e: Exception) {
            fail(job, e)
        } finally {
            dir.deleteRecursively()
            File(job.infoFile).delete()
            Downloads.changed()
        }
    }

    private fun isResult(file: File, job: DownloadJob) =
        if (job.kind == "mp3") file.extension == "mp3" else file.extension !in LEFTOVERS

    /**
     * Starts from the details the link sheet already fetched, so nothing is read twice. yt-dlp
     * resumes what it already has, so a retry after a dropped connection loses little. The last
     * try goes without the fast client, in case that is what failed.
     */
    private fun fetch(job: DownloadJob, dir: File) {
        val first = if (File(job.infoFile).isFile && !job.playlist) SAVED_INFO else FAST
        for (attempt in first..DEFAULTS) {
            try {
                val request = requestFor(job, dir, attempt)
                YoutubeDL.getInstance().execute(request, job.id) { progress, _, line ->
                    job.progress = progress.coerceIn(0f, 100f)
                    job.stage = stageOf(line, job.stage)
                    report(job)
                }
                return
            } catch (e: YoutubeDLException) {
                Log.w("Downloads", "Attempt $attempt failed: ${e.message?.takeLast(400)}")
                if (attempt == DEFAULTS) throw e
            }
        }
    }

    private fun fail(job: DownloadJob, e: Exception) {
        job.status = "failed"
        job.error = Bridge.friendlyError(e)
        finished(job, "Download failed")
    }

    private fun requestFor(job: DownloadJob, dir: File, attempt: Int) =
        Engine.request(this, job.url, fast = attempt != DEFAULTS, access = job.access)
            .addOption("-o", "${dir.absolutePath}/%(title).120B.%(ext)s")
            .addOption("--windows-filenames")
            .addOption("--no-mtime")
            .addOption("--embed-metadata")
            .addOption("--concurrent-fragments", "4")
            .apply {
                if (attempt == SAVED_INFO) addOption("--load-info-json", job.infoFile)
                if (job.playlist) addOption("--yes-playlist").addOption("--ignore-errors")
                else addOption("--no-playlist")
                when (job.kind) {
                    "mp3" -> {
                        addOption("-f", "bestaudio/best")
                        addOption("-x")
                        addOption("--audio-format", "mp3")
                        addOption("--audio-quality", "${job.quality}K")
                        addOption("--embed-thumbnail")
                        addOption("--convert-thumbnails", "jpg")
                    }
                    "mp4" -> {
                        addOption("-f", "bv*+ba/b")
                        addOption("-S", "res:${job.quality},vcodec:h264,acodec:m4a")
                        addOption("--merge-output-format", "mp4")
                        // Single-file sources skip merging, and some sites only offer ogv or flv.
                        addOption("--recode-video", "mp4")
                    }
                    "audio" -> {
                        addOption("-f", job.selector)
                        if (job.convert.isNotEmpty()) addOption("-x").addOption("--audio-format", job.convert)
                    }
                    else -> {
                        addOption("-f", job.selector)
                        addOption("--merge-output-format", "webm/mkv")
                    }
                }
            }

    private fun stageOf(line: String, previous: String) = when {
        line.startsWith("[ExtractAudio]") -> "Converting to MP3"
        line.startsWith("[Merger]") -> "Joining video and audio"
        line.startsWith("[VideoConvertor]") -> "Converting to MP4"
        line.startsWith("[EmbedThumbnail]") || line.startsWith("[Metadata]") -> "Adding cover and tags"
        line.startsWith("[download]") -> "Downloading"
        else -> previous
    }

    /** Copies into the public Music or Movies folder so it survives uninstalling and shows in other apps. */
    private fun publish(file: File, video: Boolean) {
        val collection =
            if (video) MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
            else MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, file.name)
            put(MediaStore.MediaColumns.MIME_TYPE, mimeOf(file, video))
            put(MediaStore.MediaColumns.RELATIVE_PATH, if (video) "Movies/Seitify" else "Music/Seitify")
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = contentResolver.insert(collection, values)
            ?: throw IllegalStateException("Could not create the file")
        contentResolver.openOutputStream(uri)!!.use { out ->
            file.inputStream().use { it.copyTo(out) }
        }
        contentResolver.update(
            uri, ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }, null, null
        )
    }

    /** Android refuses a video type in the audio collection, and webm files are typed as video. */
    private fun mimeOf(file: File, video: Boolean): String {
        val known = MimeTypeMap.getSingleton().getMimeTypeFromExtension(file.extension)
        if (video) return known ?: "video/${file.extension}"
        return known?.takeIf { it.startsWith("audio/") } ?: "audio/${file.extension}"
    }

    private fun report(job: DownloadJob) {
        val now = System.currentTimeMillis()
        if (now - lastNote < 500) return
        lastNote = now
        notes.notify(NOTE_ID, note(job.title, job.stage, job.progress.toInt()))
        Downloads.changed()
    }

    private fun finished(job: DownloadJob, text: String) {
        notes.notify(UUID.randomUUID().hashCode(), note(job.title, text, null))
    }

    private fun note(title: String, text: String, progress: Int?): Notification {
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE
        )
        return Notification.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_seitify)
            .setContentTitle(title)
            .setContentText(text)
            .setContentIntent(open)
            .setAutoCancel(progress == null)
            .setOngoing(progress != null)
            .apply { if (progress != null) setProgress(100, progress.coerceAtLeast(0), progress < 0) }
            .build()
    }

    override fun onDestroy() {
        scope.cancel()
        super.onDestroy()
    }

    private companion object {
        const val CHANNEL = "downloads"
        const val NOTE_ID = 4201
        const val SAVED_INFO = 0
        const val FAST = 1
        const val DEFAULTS = 2
        val LEFTOVERS = setOf("part", "ytdl", "temp", "jpg", "jpeg", "png", "webp", "json", "vtt", "srt")
    }
}
