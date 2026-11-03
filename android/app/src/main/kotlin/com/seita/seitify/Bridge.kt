package com.seita.seitify

import android.Manifest
import android.app.Activity
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.MediaStore
import android.util.Rational
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import java.lang.ref.WeakReference
import java.util.UUID

/**
 * Everything Dart calls. It is process-wide, not owned by the activity, because the audio service
 * keeps Dart running after the activity is gone and the next online track still has to resolve.
 */
object Bridge {
    const val PERMISSION_REQUEST = 7301
    const val BROWSER_REQUEST = 7302
    const val BACKUP_REQUEST = 7303
    private val SHORTCUTS = setOf(WidgetState.ACTION_SEARCH, WidgetState.ACTION_LINK, WidgetState.ACTION_LIKED)

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val main = Handler(Looper.getMainLooper())
    private val url = Regex("""https?://\S+""")

    private lateinit var app: Context
    private var channel: MethodChannel? = null
    private var sink: EventChannel.EventSink? = null
    private var activity = WeakReference<Activity>(null)
    private var permissionResult: MethodChannel.Result? = null
    private var pendingShare: String? = null
    private var pendingAction: String? = null
    private var browserResult: MethodChannel.Result? = null
    private var backupResult: MethodChannel.Result? = null

    fun attach(messenger: BinaryMessenger, host: Activity) {
        app = host.applicationContext
        activity = WeakReference(host)
        channel = MethodChannel(messenger, "seitify/native").also { it.setMethodCallHandler(::onCall) }
        EventChannel(messenger, "seitify/downloads").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                sink = events
                events.success(Downloads.snapshot())
            }

            override fun onCancel(arguments: Any?) {
                sink = null
            }
        })
        Downloads.listener = { list -> main.post { sink?.success(list) } }
    }

    private fun onCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "hasMediaPermission" -> result.success(hasPermission())
            "requestMediaPermission" -> requestPermission(result)
            "takeShare" -> result.success(pendingShare.also { pendingShare = null })
            "takeAction" -> result.success(pendingAction.also { pendingAction = null })
            "isOnline" -> result.success(Engine.isOnline(app))
            "updateWidget" -> {
                WidgetState.save(app, call.arguments as Map<*, *>)
                result.success(null)
            }
            "pinWidget" -> result.success(WidgetState.pin(app, call.argument("kind")!!))
            "renderWidget" -> result.success(
                WidgetState.renderPreview(
                    app, call.argument("kind")!!, call.argument("width")!!, call.argument("height")!!,
                )
            )
            "setAutoPip" -> {
                (activity.get() as? MainActivity)?.setAutoPip(aspect(call))
                result.success(null)
            }
            "enterPip" -> result.success((activity.get() as? MainActivity)?.enterPip(aspect(call)) ?: false)
            "keepScreenOn" -> {
                val flag = android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                activity.get()?.window?.let { if (call.argument<Boolean>("on") == true) it.addFlags(flag) else it.clearFlags(flag) }
                result.success(null)
            }
            "openBrowser" -> openBrowser(call, result)
            "pickBackup" -> pickBackup(result)
            "setUpdateChannel" -> {
                Engine.setChannel(app, call.argument("channel")!!)
                result.success(null)
            }
            "isMetered" -> result.success(Engine.isMetered(app))
            "download" -> {
                val id = UUID.randomUUID().toString()
                Downloads.enqueue(
                    app,
                    DownloadJob(
                        id,
                        call.argument("url")!!,
                        call.argument("kind")!!,
                        call.argument("label")!!,
                        call.argument("quality")!!,
                        call.argument("selector") ?: "",
                        call.argument("convert") ?: "",
                        call.argument("playlist") ?: false,
                        call.argument("title") ?: "Download",
                        call.argument("thumbnail") ?: "",
                        call.argument("infoFile") ?: "",
                        SiteAccess.from(call.argument<Map<*, *>>("access")),
                    ),
                )
                result.success(id)
            }
            "cancelDownload" -> {
                Downloads.cancel(call.argument("id")!!)
                result.success(null)
            }
            "clearDownload" -> {
                Downloads.clear(call.argument("id")!!)
                result.success(null)
            }
            else -> background(call, result)
        }
    }

    private fun background(call: MethodCall, result: MethodChannel.Result) {
        scope.launch {
            try {
                val value = when (call.method) {
                    "scanLibrary" -> MediaLibrary.scan(app, call.argument("minSeconds") ?: 30)
                    "artwork" -> MediaLibrary.artwork(app, call.argument("uri")!!, call.argument("id")!!)
                    "saveBackup" -> saveBackup(call.argument("name")!!, call.argument("json")!!)
                    else -> {
                        Engine.ensureReady(app)
                        engineCall(call)
                    }
                }
                main.post { result.success(value) }
            } catch (e: Exception) {
                main.post { result.error("native", friendlyError(e), null) }
            }
        }
    }

    private fun engineCall(call: MethodCall): Any? = when (call.method) {
        "warm" -> null
        "engineVersion" -> Engine.version(app)
        "updateEngine" -> Engine.update(app)
        "resolve" -> Engine.resolve(
            app, call.argument("url")!!, call.argument("quality") ?: "normal", access(call),
        )
        "probe" -> Engine.probe(app, call.argument("url")!!, access(call))
        "resolveVideo" -> Engine.resolveVideo(
            app, call.argument("url")!!, call.argument("height") ?: 720, access(call),
        )
        "search" -> Engine.search(app, call.argument("query")!!, call.argument("limit") ?: 20)
        "radio" -> Engine.radio(app, call.argument("id")!!)
        else -> throw IllegalArgumentException("Unknown call ${call.method}")
    }

    private fun access(call: MethodCall) = SiteAccess.from(call.argument<Map<*, *>>("access"))

    private fun aspect(call: MethodCall): Rational? {
        val width = call.argument<Int>("width") ?: return null
        val height = call.argument<Int>("height") ?: return null
        return if (width > 0 && height > 0) Rational(width, height) else null
    }

    private fun openBrowser(call: MethodCall, result: MethodChannel.Result) {
        val host = activity.get()
        if (host == null) {
            result.success(null)
            return
        }
        browserResult?.success(null)
        browserResult = result
        val intent = Intent(host, BrowserActivity::class.java).putExtra("url", call.argument<String>("url"))
        for (key in listOf("background", "surface", "text", "muted", "accent", "onAccent")) {
            call.argument<Number>(key)?.let { intent.putExtra(key, it.toInt()) }
        }
        try {
            host.startActivityForResult(intent, BROWSER_REQUEST)
        } catch (e: android.content.ActivityNotFoundException) {
            browserResult = null
            result.error("native", "This phone cannot show web pages", null)
        }
    }

    private fun pickBackup(result: MethodChannel.Result) {
        val host = activity.get()
        if (host == null) {
            result.success(null)
            return
        }
        backupResult?.success(null)
        backupResult = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType("*/*")
            .putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("application/json", "text/plain", "application/octet-stream"))
        try {
            host.startActivityForResult(intent, BACKUP_REQUEST)
        } catch (e: android.content.ActivityNotFoundException) {
            backupResult = null
            result.error("native", "This phone has no file picker to choose a backup with", null)
        }
    }

    /** Kept in Downloads/Seitify, which survives uninstalling, unlike the app's own storage. */
    private fun saveBackup(name: String, json: String): String {
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, "application/json")
            put(MediaStore.MediaColumns.RELATIVE_PATH, "Download/Seitify")
        }
        val uri = app.contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
            ?: throw IllegalStateException("Could not create the backup file")
        app.contentResolver.openOutputStream(uri)!!.use { it.write(json.toByteArray()) }
        return "Download/Seitify/$name"
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        when (requestCode) {
            BROWSER_REQUEST -> {
                val result = browserResult ?: return
                browserResult = null
                if (resultCode != Activity.RESULT_OK || data == null) {
                    result.success(null)
                    return
                }
                result.success(
                    mapOf(
                        "url" to data.getStringExtra("url"),
                        "page" to data.getStringExtra("page"),
                        "title" to data.getStringExtra("title"),
                        "access" to SiteAccess(
                            data.getStringExtra("cookies").orEmpty(),
                            data.getStringExtra("referer").orEmpty(),
                            data.getStringExtra("userAgent").orEmpty(),
                        ).toMap(),
                    )
                )
            }
            BACKUP_REQUEST -> {
                val result = backupResult ?: return
                backupResult = null
                val uri = data?.data
                if (resultCode != Activity.RESULT_OK || uri == null) {
                    result.success(null)
                    return
                }
                try {
                    val text = app.contentResolver.openInputStream(uri)!!.use { it.readBytes().decodeToString() }
                    result.success(text)
                } catch (e: Exception) {
                    result.error("native", "Could not read that file", null)
                }
            }
        }
    }

    fun onPip(active: Boolean) {
        main.post { channel?.invokeMethod("pip", active) }
    }

    /** yt-dlp failures carry a whole log. The last ERROR line is the part worth showing. */
    fun friendlyError(e: Exception): String {
        val message = e.message ?: "Something went wrong"
        if ("unable to obtain file audio codec" in message) return "This video has no sound"
        if ("Unsupported URL" in message) return "This site is not supported"
        if ("cookies" in message) return "This video needs a login, which Seitify does not support"
        return message.lines().lastOrNull { it.startsWith("ERROR:") }
            ?.removePrefix("ERROR:")?.substringBefore("; please report")?.trim()
            ?: message.lines().firstOrNull { it.isNotBlank() }?.take(200)
            ?: "Something went wrong"
    }

    private fun permissions() =
        if (Build.VERSION.SDK_INT >= 33) {
            arrayOf(
                Manifest.permission.READ_MEDIA_AUDIO,
                Manifest.permission.READ_MEDIA_VIDEO,
                Manifest.permission.POST_NOTIFICATIONS,
            )
        } else {
            arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE)
        }

    private fun hasPermission(): Boolean {
        val needed =
            if (Build.VERSION.SDK_INT >= 33) Manifest.permission.READ_MEDIA_AUDIO
            else Manifest.permission.READ_EXTERNAL_STORAGE
        return app.checkSelfPermission(needed) == PackageManager.PERMISSION_GRANTED
    }

    private fun requestPermission(result: MethodChannel.Result) {
        val host = activity.get()
        if (host == null) {
            result.success(hasPermission())
            return
        }
        permissionResult = result
        host.requestPermissions(permissions(), PERMISSION_REQUEST)
    }

    fun onPermissionResult() {
        permissionResult?.success(hasPermission())
        permissionResult = null
    }

    /** A shared link lands here. Dart may not be running yet, so it is also kept for takeShare. */
    fun onIntent(intent: Intent?) {
        val action = intent?.action
        if (action in SHORTCUTS) {
            pendingAction = action
            channel?.invokeMethod("action", action, object : MethodChannel.Result {
                override fun success(result: Any?) {
                    pendingAction = null
                }

                override fun error(code: String, message: String?, details: Any?) = Unit

                override fun notImplemented() = Unit
            })
            return
        }
        if (action != Intent.ACTION_SEND) return
        val shared = intent.getStringExtra(Intent.EXTRA_TEXT)?.let { url.find(it)?.value } ?: return
        pendingShare = shared
        channel?.invokeMethod("shared", shared, object : MethodChannel.Result {
            override fun success(result: Any?) {
                pendingShare = null
            }

            override fun error(code: String, message: String?, details: Any?) = Unit

            override fun notImplemented() = Unit
        })
    }
}
