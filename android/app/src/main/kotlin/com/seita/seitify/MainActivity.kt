package com.seita.seitify

import android.app.PictureInPictureParams
import android.content.Intent
import android.content.res.Configuration
import android.os.Build
import android.os.Bundle
import android.util.Rational
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : AudioServiceActivity() {
    /** While a video plays, leaving the app shrinks it into a floating window instead of stopping. */
    private var autoPip: Rational? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        Bridge.attach(flutterEngine.dartExecutor.binaryMessenger, this)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Bridge.onIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        Bridge.onIntent(intent)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == Bridge.PERMISSION_REQUEST) Bridge.onPermissionResult()
    }

    @Deprecated("Activity results still arrive here for activities started with a request code")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        Bridge.onActivityResult(requestCode, resultCode, data)
    }

    /** Android only accepts shapes between 1:2.39 and 2.39:1. */
    private fun params(aspect: Rational?): PictureInPictureParams.Builder {
        val builder = PictureInPictureParams.Builder()
        if (aspect != null) {
            val ratio = aspect.toFloat().coerceIn(1 / 2.39f, 2.39f)
            builder.setAspectRatio(Rational((ratio * 1000).toInt(), 1000))
        }
        return builder
    }

    fun setAutoPip(aspect: Rational?) {
        autoPip = aspect
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            setPictureInPictureParams(params(aspect).setAutoEnterEnabled(aspect != null).build())
        }
    }

    fun enterPip(aspect: Rational?): Boolean = runCatching {
        enterPictureInPictureMode(params(aspect).build())
    }.getOrDefault(false)

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        // Newer Android does this by itself through setAutoEnterEnabled.
        val aspect = autoPip
        if (aspect != null && Build.VERSION.SDK_INT < Build.VERSION_CODES.S) enterPip(aspect)
    }

    override fun onPictureInPictureModeChanged(active: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(active, newConfig)
        Bridge.onPip(active)
    }
}
