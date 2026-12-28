package dev.songguo.songguo

import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var video: LocalVideo? = null
    private var permission: MethodChannel.Result? = null
    private var output: SoftwareOutput? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "songguo/system")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "network" -> {
                        val name = "android.permission.ACCESS_LOCAL_NETWORK"
                        if (Build.VERSION.SDK_INT < 37 ||
                            checkSelfPermission(name) == PackageManager.PERMISSION_GRANTED) {
                            result.success(true)
                        } else if (permission != null) {
                            result.success(false)
                        } else {
                            permission = result
                            requestPermissions(arrayOf(name), 5094)
                        }
                    }
                    "about" -> {
                        val info = packageManager.getPackageInfo(packageName, 0)
                        result.success("$packageName · ${info.versionName} (${info.longVersionCode})")
                    }
                    else -> result.notImplemented()
                }
            }
        video = LocalVideo(this, MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "songguo/document"))
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "songguo/software")
        output = SoftwareOutput(flutterEngine.renderer, channel)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<out String>, grantResults: IntArray
    ) {
        if (requestCode == 5094) {
            permission?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            permission = null
        } else {
            super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        }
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
        permission?.success(false)
        permission = null
        video?.dispose()
        video = null
        output?.dispose()
        output = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
