# 松果 3.0 初始化验收记录 · 2026-12-27

工程版本 `0.1.0+1`，构建类型 Debug。所有 Android 场景使用同一份 APK 和内置的 12 秒无声 H.264 测试图。模拟器架构均为 x86_64，画面取证保存在 `docs/evidence/`。

## 构建与兼容检查

| 检查 | 实测结果 |
|---|---|
| `make check` | 通过。干净目录及开发目录均完成 Rust 3 项、Flutter 7 项、Python 2 项。格式、Clippy、静态检查通过，桥接测试加载实际动态库 |
| `make apk` | 通过。Gradle 使用 JDK 21，宿主 Java 和 Kotlin 的目标版本为 17。使用同一批已跟踪源码在干净目录重新构建也通过 |
| `make verify-apk` | 通过。检查 APK 得到 minSdk 28、compileSdk 37、targetSdk 37。宿主 MainActivity 的 class 主版本 61，APK v2 调试签名与 zipalign 16 KB 对齐检查通过 |
| 本地库 | armeabi-v7a、arm64-v8a、x86_64 都包含 libmpv 和 Rust 桥接库。两种 ARM 架构只验证打包，未在设备上运行 |

## 设备回归

| 设备与命令 | 结果 | 画面差异 | 进度启动 |
|---|---|---:|---:|
| Android 9 手机，`make smoke API=28` | 通过。搜索、清空恢复、播放、软件回退和两次返回 | 16.22 | 回退后 279 ms |
| Android 15 手机，`make smoke API=35` | 通过。搜索、清空恢复、播放和两次返回 | 14.49 | 497 ms |
| Android TV 16，`make smoke TV=1` | 通过。Leanback 启动，首行 4 张完整海报，方向键和确定键进入样片，播放后返回片库 | 18.08 | 570 ms |
| Android 17，AOSP 37.0，`make smoke API=37` | 未通过。安装、启动和搜索成功，播放黑屏 | 未达标 | 598 ms |
| Android 17，AOSP 37.2，追加 `IMAGE37=37.2` | 未通过。安装、启动和搜索成功，软件回退后仍黑屏，日志有 EGL_BAD_ATTRIBUTE | 未达标 | 回退后 102 ms |

手机分辨率 1080 × 2340，电视 1920 × 1080、320 dpi。两帧截图间隔约 1 秒，表内画面差异为中央区域逐通道平均绝对差，取值范围 0–255。进度启动是单次播放进度首次推进的时间。通过回归的模拟器均显示 `hwdec-current = no`。没有取得硬解、首帧呈现时间或 P95 证据。

- 手机画面见 `api28-video-*.png`、`smoke-catalog.png`、`mobile-empty.png`、`smoke-video-*.png` 和 `smoke-returned.png`。
- 电视画面见 `smoke-tv-catalog.png`、`tv-focus.png`、`smoke-tv-video-*.png` 和 `smoke-tv-returned.png`。

## 问题与处理

1. 部分镜像的默认 GPU 输出出现 EGL 错误。Android 优先使用 MediaCodec Surface。API 28 镜像返回 `Could not open codec` 时，解码错误可能晚于进度回调，现释放原播放器并重试一次 GPU 输出和软件解码。在播放器上单独标明软件回退。
2. API 37.0 AOSP 镜像中，系统截图命令触发 gfxstream 断言。脚本改用模拟器控制台抓取屏幕，保留相同的画面亮度、饱和度和变化检查。播放时观察到 `queueCSDInputBuffer` 错误和黑屏，进度仍在推进。失败证据见 `api37-aosp-black.png`。
   另测 37.0 Google APIs 镜像，SurfaceFlinger 因图形断言反复终止，ADB 安装报 Broken pipe。该环境没有完成安装，未计入应用回归。37.2 上临时启用 ANGLE 时，图形初始化出现崩溃，未采用该配置。模拟器驱动设置已还原。
3. 电视按逻辑尺寸 960 × 540 布局，已修正列数和样片焦点。Widget 测试覆盖 360 × 780、960 × 540 和 1920 × 1080。
4. API 35 镜像启动期间系统界面曾无响应，选择等待后完成回归。若系统弹窗遮挡应用，先确认前台窗口，等待系统就绪再复测。
5. 本次环境的新版 SDK 管理器转调 Android CLI 时下载失败，项目使用 Command-line Tools 19.0，仅接受所需组件的许可。`flutter doctor` 仍可能提示其他 SDK 许可或 Linux 桌面依赖未满足。

## 交付包

本次验收的 Android 调试包为 253,141,199 字节。SHA-256 为 `11f23356ddde5923ced4423b27f5534b0ca3db242563ef4897fa7ab701cab774`。签名与构建缓存会影响其他环境的输出，未上传调试包到 Git 仓库。

索尼电视、iPhone、macOS、4K、HDR、音频直通、SMB、长播、跨端接力及其他候选引擎均待验收。
