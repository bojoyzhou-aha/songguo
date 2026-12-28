#include <android/bitmap.h>
#include <dlfcn.h>

#include <chrono>
#include <condition_variable>
#include <cstdint>
#include <memory>
#include <mutex>

namespace {
// Stable libmpv render.h ABI. Resolve against media_kit's already loaded library
// so we don't bundle a second decoder or depend on its Gradle cache location.
struct mpv_handle;
struct mpv_render_context;
enum ParamType {
    End = 0, ApiType = 1, SwSize = 17, SwFormat = 18, SwStride = 19, SwPointer = 20
};
struct Param { ParamType type; void* data; };

struct Api {
    void* library = dlopen("libmpv.so", RTLD_NOW | RTLD_LOCAL);
    template<typename T> T load(const char* symbol) {
        return library ? reinterpret_cast<T>(dlsym(library, symbol)) : nullptr;
    }
    using Context = mpv_render_context;
    using Callback = void (*)(void*);
    int (*create)(Context**, mpv_handle*, Param*) =
        load<decltype(create)>("mpv_render_context_create");
    void (*subscribe)(Context*, Callback, void*) =
        load<decltype(subscribe)>("mpv_render_context_set_update_callback");
    uint64_t (*update)(Context*) = load<decltype(update)>("mpv_render_context_update");
    int (*render)(Context*, Param*) = load<decltype(render)>("mpv_render_context_render");
    void (*destroy)(Context*) = load<decltype(destroy)>("mpv_render_context_free");
};

class Output {
    Api& api;
    mpv_render_context* context = nullptr;
    std::mutex mutex;
    std::condition_variable signal;
    bool pending = false;

    // libmpv can notify on its own threads. Never call it back from here.
    static void notify(void* data) {
        auto* self = static_cast<Output*>(data);
        std::lock_guard<std::mutex> lock(self->mutex);
        self->pending = true;
        self->signal.notify_one();
    }

public:
    explicit Output(Api& api) : api(api) {}

    bool start(mpv_handle* player) {
        if (!player || !api.create || !api.update || !api.subscribe ||
            !api.render || !api.destroy) return false;
        char backend[] = "sw";
        Param params[] = {{ApiType, backend}, {End, nullptr}};
        if (api.create(&context, player, params) < 0) return false;
        api.subscribe(context, notify, this);
        return true;
    }

    // Only the output worker calls draw and destroys the context. The timeout
    // lets it exit even while playback is paused and libmpv sends no updates.
    bool draw(JNIEnv* env, jobject bitmap) {
        {
            std::unique_lock<std::mutex> lock(mutex);
            if (!signal.wait_for(lock, std::chrono::milliseconds(100),
                                 [&] { return pending; })) return false;
            pending = false;
        }
        if (!(api.update(context) & 1u)) return false;  // MPV_RENDER_UPDATE_FRAME
        AndroidBitmapInfo info{};
        void* pixels = nullptr;
        if (AndroidBitmap_getInfo(env, bitmap, &info) != 0 ||
            info.format != ANDROID_BITMAP_FORMAT_RGBA_8888 ||
            AndroidBitmap_lockPixels(env, bitmap, &pixels) != 0) return false;
        int size[] = {static_cast<int>(info.width), static_cast<int>(info.height)};
        size_t stride = info.stride;
        char format[] = "rgb0";
        Param frame[] = {{SwSize, size}, {SwFormat, format}, {SwStride, &stride},
                         {SwPointer, pixels}, {End, nullptr}};
        const int status = api.render(context, frame);
        AndroidBitmap_unlockPixels(env, bitmap);
        return status >= 0;
    }

    ~Output() {
        if (context) {
            api.subscribe(context, nullptr, nullptr);
            api.destroy(context);
        }
    }
};
}  // namespace

extern "C" JNIEXPORT jlong JNICALL
Java_dev_songguo_songguo_SoftwareOutput_attach(JNIEnv*, jobject, jlong player) {
    static Api api;
    auto output = std::make_unique<Output>(api);
    if (!output->start(reinterpret_cast<mpv_handle*>(player))) return 0;
    return reinterpret_cast<jlong>(output.release());
}

extern "C" JNIEXPORT jboolean JNICALL
Java_dev_songguo_songguo_SoftwareOutput_draw(JNIEnv* env, jobject, jlong handle, jobject bitmap) {
    return reinterpret_cast<Output*>(handle)->draw(env, bitmap);
}

extern "C" JNIEXPORT void JNICALL
Java_dev_songguo_songguo_SoftwareOutput_detach(JNIEnv*, jobject, jlong handle) {
    delete reinterpret_cast<Output*>(handle);
}
