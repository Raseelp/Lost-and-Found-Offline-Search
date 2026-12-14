package dev.raseel.lostandfound.features.cutout

import android.content.Intent
import android.graphics.Color
import android.os.Bundle
import androidx.core.view.WindowCompat
import dev.raseel.lostandfound.MainActivity
import dev.raseel.lostandfound.features.library.SafPicker
import dev.raseel.lostandfound.features.library.SafPickerActivity
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * "Lift subject" in another app's share sheet: a screen of its own, opened on top of that app, so that back returns to
 * it. It runs only the lift screen (liftMain on the Dart side) with only the calls that screen makes (the cut-out ones,
 * and picking a photo to add to a sticker), not the app, so nothing of the app's start (splash, tour, model download) comes in the way and what is open in the app stays as it was.
 */
class LiftActivity : FlutterActivity() {

    private val cutout = CutoutChannel(this)
    private val picker = SafPicker(this)

    override fun getDartEntrypointFunctionName(): String = "liftMain"

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        WindowCompat.setDecorFitsSystemWindows(window, false)
        window.statusBarColor = Color.TRANSPARENT
        window.navigationBarColor = Color.BLACK
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, MainActivity.CHANNEL)
            .setMethodCallHandler { call, result ->
                when {
                    call.method == "pickImage" -> picker.pick(SafPickerActivity.MODE_IMAGE, result)
                    !cutout.handle(call, result) -> result.notImplemented()
                }
            }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        picker.onResult(requestCode, resultCode, data)
    }

    override fun onDestroy() {
        cutout.release()
        super.onDestroy()
    }
}
