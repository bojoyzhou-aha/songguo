package dev.songguo.songguo

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var video: LocalVideo? = null
    private var output: SoftwareOutput? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        video = LocalVideo(this, MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "songguo/document"))
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "songguo/software")
        output = SoftwareOutput(flutterEngine.renderer, channel)
    }

    @Deprecated("FlutterActivity uses the legacy activity result callback")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == LocalVideo.PICK_VIDEO) {
            video?.selected(resultCode, data)
        } else {
            super.onActivityResult(requestCode, resultCode, data)
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        video?.dispose()
        video = null
        output?.dispose()
        output = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
