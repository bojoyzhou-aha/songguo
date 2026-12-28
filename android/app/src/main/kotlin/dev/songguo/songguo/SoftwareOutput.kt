package dev.songguo.songguo

import android.graphics.Bitmap
import android.os.Handler
import android.os.Looper
import android.view.Surface
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry

// Only used after a failed MediaCodec attempt. Frame buffers stay in native code.
class SoftwareOutput(
    private val textures: TextureRegistry,
    private val channel: MethodChannel
) {
    private inner class Entry(val texture: TextureRegistry.SurfaceTextureEntry) {
        @Volatile var frames = 0
        @Volatile var closing = false
        var onClosed: (() -> Unit)? = null
    }
    private val entries = mutableMapOf<Long, Entry>()
    private val main = Handler(Looper.getMainLooper())

    private external fun attach(player: Long): Long
    private external fun draw(handle: Long, bitmap: Bitmap): Boolean
    private external fun detach(handle: Long)

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "create" -> {
                    val player = call.argument<Number>("player")!!.toLong()
                    val width = call.argument<Int>("width")!!
                    val height = call.argument<Int>("height")!!
                    val texture = textures.createSurfaceTexture()
                    texture.surfaceTexture().setDefaultBufferSize(width, height)
                    val surface = Surface(texture.surfaceTexture())
                    val handle = try {
                        System.loadLibrary("songguo_video")
                        attach(player)
                    } catch (_: UnsatisfiedLinkError) {
                        0L
                    }
                    if (handle == 0L) {
                        surface.release()
                        texture.release()
                        result.error("output", "无法初始化软件画面输出", null)
                    } else {
                        val entry = Entry(texture)
                        entries[texture.id()] = entry
                        Thread({ render(entry, surface, handle, width, height) }, "SongguoVideo").start()
                        result.success(texture.id())
                    }
                }
                "frames" -> result.success(entries[(call.arguments as Number).toLong()]?.frames ?: -1)
                "release" -> release((call.arguments as Number).toLong(), result)
                else -> result.notImplemented()
            }
        }
    }

    private fun render(entry: Entry, surface: Surface, handle: Long, width: Int, height: Int) {
        try {
            // CPU locks on the emulator's gralloc buffer can abort the process.
            // Render to one reusable bitmap, then submit it via the platform canvas.
            val image = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            image.setHasAlpha(false)
            while (!entry.closing) {
                if (!draw(handle, image) || entry.closing) continue
                val canvas = surface.lockHardwareCanvas()
                try {
                    canvas.drawBitmap(image, 0f, 0f, null)
                } finally {
                    surface.unlockCanvasAndPost(canvas)
                }
                entry.frames++
            }
        } catch (_: RuntimeException) {
            entry.frames = -1
        } finally {
            surface.release()
            detach(handle)
            main.post {
                entries.remove(entry.texture.id())
                entry.texture.release()
                entry.onClosed?.invoke()
            }
        }
    }

    private fun release(id: Long, result: MethodChannel.Result?) {
        val entry = entries[id]
        if (entry == null) {
            result?.success(null)
            return
        }
        if (result != null) entry.onClosed = { result.success(null) }
        entry.closing = true
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        entries.keys.toList().forEach { release(it, null) }
    }
}
