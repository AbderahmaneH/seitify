package com.seita.seitify

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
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

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val main = Handler(Looper.getMainLooper())
    private val url = Regex("""https?://\S+""")

    private lateinit var app: Context
    private var channel: MethodChannel? = null
    private var sink: EventChannel.EventSink? = null
    private var activity = WeakReference<Activity>(null)
    private var permissionResult: MethodChannel.Result? = null
    private var pendingShare: String? = null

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
            "isMetered" -> result.success(Engine.isMetered(app))
            "isOnline" -> result.success(Engine.isOnline(app))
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
        "resolve" -> Engine.resolve(app, call.argument("url")!!, call.argument("quality") ?: "normal")
        "probe" -> Engine.probe(app, call.argument("url")!!)
        "search" -> Engine.search(app, call.argument("query")!!, call.argument("limit") ?: 20)
        "radio" -> Engine.radio(app, call.argument("id")!!)
        else -> throw IllegalArgumentException("Unknown call ${call.method}")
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
        if (intent?.action != Intent.ACTION_SEND) return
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
