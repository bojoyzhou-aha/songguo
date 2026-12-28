package dev.songguo.songguo

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.os.ParcelFileDescriptor
import android.system.Os
import android.system.OsConstants
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import kotlin.concurrent.thread

// A temporary read grant and descriptor are sufficient for one playback session.
class LocalVideo(private val activity: Activity, private val channel: MethodChannel) {
    companion object { const val PICK_VIDEO = 5093 }

    private var pending: MethodChannel.Result? = null
    private val details = mutableMapOf<String, Map<String, String>>()
    private val files = mutableMapOf<String, ParcelFileDescriptor>()

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "pick" -> pick(result)
                "info" -> result.success(details[call.arguments])
                "rewind" -> {
                    val file = files[call.arguments]
                    try {
                        if (file == null) throw IOException()
                        Os.lseek(file.fileDescriptor, 0, OsConstants.SEEK_SET)
                        result.success(null)
                    } catch (_: Exception) {
                        result.error("unreadable", "请重新选择可定位的视频文件", null)
                    }
                }
                "release" -> {
                    details.remove(call.arguments)
                    files.remove(call.arguments)?.closeQuietly()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun pick(result: MethodChannel.Result) {
        if (pending != null) {
            result.error("busy", "选择器已打开", null)
            return
        }
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "video/*"
            putExtra(Intent.EXTRA_LOCAL_ONLY, true)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        try {
            pending = result
            activity.startActivityForResult(intent, PICK_VIDEO)
        } catch (_: ActivityNotFoundException) {
            pending = null
            result.error("unavailable", "设备没有文件选择器", null)
        } catch (_: SecurityException) {
            pending = null
            result.error("denied", "无法访问文件选择器", null)
        }
    }

    fun selected(code: Int, data: Intent?) {
        val result = pending ?: return
        val uri = data?.data
        if (code != Activity.RESULT_OK || uri?.scheme != "content") {
            pending = null
            if (code == Activity.RESULT_CANCELED) result.success(null)
            else result.error("unreadable", "文件不可用", null)
            return
        }
        thread(name = "SongguoDocument") {
            val file = try {
                activity.contentResolver.openFileDescriptor(uri, "r")
            } catch (_: SecurityException) {
                null
            } catch (_: IOException) {
                null
            } catch (_: IllegalArgumentException) {
                null
            }
            val name = runCatching {
                activity.contentResolver.query(uri, arrayOf("_display_name"), null, null, null)
                    ?.use { if (it.moveToFirst()) it.getString(0) else null }
            }.getOrNull().orEmpty()
            activity.runOnUiThread {
                if (pending !== result) {
                    file?.closeQuietly()
                    return@runOnUiThread
                }
                pending = null
                if (file == null || file.statSize == 0L) {
                    file?.closeQuietly()
                    result.error("unreadable", "文件为空或访问权限已失效", null)
                } else {
                    val key = "fd://${file.fd}"
                    files[key] = file
                    details[key] = mapOf("id" to uri.toString(), "name" to name)
                    result.success(key)
                }
            }
        }
    }

    private fun ParcelFileDescriptor.closeQuietly() {
        try { close() } catch (_: IOException) { /* Already closed. */ }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        pending?.success(null)
        pending = null
        files.values.forEach { it.closeQuietly() }
        details.clear()
        files.clear()
    }
}
