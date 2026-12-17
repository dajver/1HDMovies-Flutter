package com.dajver.one_hd_movies

import android.app.PictureInPictureParams
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.os.Build
import android.util.Rational
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Picture in Picture for the player (channel "onehd/pip"): the whole activity
 * shrinks into the system PiP window. Dart tells us when a video is playing
 * (`setAutoEnter`) so leaving the app enters PiP automatically, and can enter
 * it from the player's PiP button (`enter`). Mode changes are reported back
 * (`pipChanged`) so the player can hide its controls.
 */
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var autoEnter = false
    private var aspect = Rational(16, 9)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "onehd/pip").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "isSupported" -> result.success(isPipSupported())
                    "setAutoEnter" -> {
                        autoEnter = call.argument<Boolean>("enabled") ?: false
                        updateAspect(call.argument("width"), call.argument("height"))
                        applyParams()
                        result.success(null)
                    }
                    "enter" -> {
                        updateAspect(call.argument("width"), call.argument("height"))
                        result.success(enterPip())
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    private fun isPipSupported(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)

    private fun updateAspect(width: Int?, height: Int?) {
        if (width != null && height != null && width > 0 && height > 0) {
            // The system rejects ratios outside ~2.39:1 … 1:2.39.
            val r = width.toDouble() / height
            aspect = if (r in 0.42..2.39) Rational(width, height) else Rational(16, 9)
        }
    }

    private fun params(): PictureInPictureParams? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return null
        val builder = PictureInPictureParams.Builder().setAspectRatio(aspect)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            // Android 12+: the system enters PiP on its own (smooth animation).
            builder.setAutoEnterEnabled(autoEnter).setSeamlessResizeEnabled(true)
        }
        return builder.build()
    }

    private fun applyParams() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && isPipSupported()) {
            params()?.let { setPictureInPictureParams(it) }
        }
    }

    private fun enterPip(): Boolean {
        if (!isPipSupported()) return false
        return params()?.let { enterPictureInPictureMode(it) } ?: false
    }

    /** Android 8–11: leaving the app (home / recents) while a video plays. */
    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (autoEnter && Build.VERSION.SDK_INT in Build.VERSION_CODES.O until Build.VERSION_CODES.S) enterPip()
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        channel?.invokeMethod("pipChanged", isInPictureInPictureMode)
    }
}
