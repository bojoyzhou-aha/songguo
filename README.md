# 松果 3.0 · 开发入口

**下一项是 SG-01a，排查 Android 17 模拟器播放黑屏。** API 28、35 手机和 API 36 电视模拟器已通过播放回归。API 37 可编译、安装、启动和搜索，视频画面验收仍未通过。当前用 Flutter 共享界面、Rust 处理检索，`media_kit` 接入 libmpv。最终引擎待同设备对比后确定。

## 分平台硬件验收

[测试指南](docs/acceptance/TESTING.md) · [公共功能用例](docs/acceptance/common/README.md) · [Mac 专项用例](docs/acceptance/macos/cases.md) · [iOS 专项用例](docs/acceptance/ios/cases.md)

[验收说明与报告归档](docs/acceptance/README.md) · [Mac](docs/acceptance/macos/README.md) · [iPhone](docs/acceptance/ios/README.md) · [Android 手机](docs/acceptance/android/README.md)

Mac 已完成 [2026-12-28 Release 部分实测](docs/acceptance/macos/reports/2026-12-28_build-1_mac-m3pro_r02.md)：固定查询、S0 动态画面和三轮关闭/退出重开有证据；[输入自动化待复核及其他阻塞](docs/acceptance/macos/failures/2026-12-28_build-1_mac-m3pro_r02.md)单独归档。完整平台、iOS 和发布验收未完成，不能替代 SG-02 的电视/iPhone 与选片要求。

[松果 3 实体电视硬件验收说明](docs/acceptance/tv/README.md) · **待实测**。在实体电视上使用独立于 ADB 的远程遥控器操作，以实屏画面和声音取证。模拟器回归、手机运行和投屏到电视均不能代替本项。

## Android 兼容范围

| 项目 | 版本 |
|---|---|
| Gradle 运行环境 | JDK 21 |
| Java 与 Kotlin 字节码 | JVM 17，class 主版本 61 |
| 最低版本 | Android 9，API 28 |
| 编译与目标版本 | Android 17，compileSdk 37，targetSdk 37 |
| 工具链 | Android Gradle 插件 9.3.1，Gradle 9.5.0，Build Tools 37.0.0 |

手机和电视共用一个 APK。工程初始化版本为 `0.1.0+1`。最低版本和目标版本固定在 `android/app/build.gradle.kts`，升级 Flutter 时不跟随模板默认值变更。

## 从这里继续

进入含 `Makefile` 的目录。开发顺序见 `docs/todolist.md`，验收条件见 `docs/acceptance.md`，设备实测见 `docs/baseline.md`，模块和设计决策见 `docs/architecture.md`。

```bash
make next
make check
```

- `make next` 读取第一条未完成任务。`make check` 运行格式、静态检查、Rust、Flutter、跨语言和验收脚本测试。首次会获取锁定依赖。
- 打开应用后，输入“海”会显示《海岸来信》《星海以外》，输入“海 电影”只保留《星海以外》。6 部示例作品只提供剧照。点击右上角“播放测试”，选择 `sg-smoke.mp4` 观看 12 秒无声测试图案。
- 每次完成一项，在任务清单勾选并附上命令、设备、结果和证据。硬解验收必须附实际解码器及平台证据。模拟器只用于功能回归。

## SG-01a 的复现步骤

使用下方命令，将 `API=28` 改为 `API=37` 复现。先看 `build/smoke-37/video-1.png` 和 `video-2.png`。结合 MediaCodec、EGL 和播放器日志确认是否输出了有效帧。进度启动不能证明画面可见。修复后使用相同 APK 重跑四组设备回归，再开始 SG-02。真机测试可并行进行。

## SG-02 的首个开发提交

1. 先按 [TV 硬件实测流程](docs/acceptance/tv/README.md) 在索尼电视通过非 ADB 渠道安装 Profile 或 Release 包，使用方向键和确定键播放自带短片，核对画面变化与两次返回。再在 Mac 上构建 iPhone 版本，用同一短片对照。记录设备型号、系统、引擎和输出方式。
2. 从 `lib/src/playback/samples.dart` 增加“打开本地文件”。保留内置短片，抽出资源描述对象区分包内路径和系统文件句柄。Android 使用系统选择器，Apple 使用系统文档选择器。取消时保留列表和原焦点，授权失效时提示重新选择。
3. 在 `lib/src/playback/mpv_probe.dart` 打开获准的本地资源，验证暂停、拖动、退出和再次打开。不要把目录、访问令牌和媒体数据传给 Rust，也不要把真实影片打进 APK。
4. 为资源选择成功、取消、撤权和无效文件补测试。运行 `make check`，按 A2 记录两端结果。缺少设备时可以完成选择器开发和自动测试，A2 继续保持待测。

下一次开发会话可以直接使用下面的指令。

> 在松果工程中读取 README.md、docs/todolist.md 和 docs/acceptance.md。执行 make next。先处理 SG-01a，保留现有样片和画面检查。通过后接入 SG-02 本地文件选择与授权失败处理，运行自动验收，分开报告模拟器和真机结果。更新任务状态和复现步骤。

## Android 构建与验收

按下节准备环境后，在工程根目录执行。调试包输出到 `build/app/outputs/flutter-apk/app-debug.apk`。

```bash
make apk
make verify-apk
make emulator API=28
```

模拟器在前台运行。等待开机后，在第二个终端执行同一组参数的验收和关机命令。

```bash
make smoke API=28
API=28 bash tools/android.sh stop
```

| 设备 | 用于 setup、emulator、smoke 和 stop 的参数 | 专用模拟器 | 截图目录 |
|---|---|---|---|
| Android 9 手机 | `API=28` | sg28 | `build/smoke-28/` |
| Android 15 手机 | `API=35` 或省略 | sg35 | `build/smoke/` |
| Android TV | `TV=1` | sgtv36 | `build/smoke-tv/` |
| Android 17 手机 | `API=37` | sg37 | `build/smoke-37/` |

手机默认使用端口 5554，电视使用 5556。API 37 追加 `IMAGE37=37.2` 可复现另一款 Android 17 镜像，使用 sg372、端口 5558 和 `build/smoke-37.2/`。每次只运行一个模拟器。Linux 上默认使用已有 KVM 权限。若 `/dev/kvm` 仅 root 可读写且有 sudo 授权，可在 `make emulator` 追加 `TEMP_KVM=1`。启动脚本检查原始权限，临时为当前用户添加 ACL，ADB 可用后恢复。

以下设备命令仅用于开发调试，禁止用于 TV 硬件验收。连接已授权的 Android 真机后用 `bash tools/android.sh devices` 查设备 ID，再用 `make run DEVICE=设备ID` 启动 Profile 构建。正式测量前核对构建类型。调试包的耗时不可作为性能基线。

## 新环境准备

- 本次验证使用 Flutter 3.50.4、Dart 3.14.4、Rust 1.100.0、JDK 21、Python 3.11 和 Make。先确保 Flutter 与 rustup 可用，运行 `rustup toolchain install 1.100.0 --profile minimal --component rustfmt,clippy`。在新环境中将该工具链用于本项目。模拟器画面校验需要 Python 的 Pillow。
- 在 Linux x86_64 上按需要运行 `make android-setup API=28`、`make android-setup API=35`、`make android-setup API=37` 或 `make android-setup TV=1`。首次按需确认组件许可。脚本使用 SDK 包 `platforms;android-37.0` 和 Build Tools 37.0.0，另保留插件依赖的 SDK 36 和 Build Tools 36.0.0。NDK 28.2.13676358 和 CMake 3.22.1 见 `tools/android.sh`。SDK 与模拟器缓存不随源码分发。
- iPhone 与 macOS 需要 Mac、Xcode、对应目标工具链及插件所需的 CocoaPods。先运行 `make deps` 和 `flutter devices`。iPhone 用 Xcode 设置开发签名，再执行 `flutter run --profile -d 设备ID`，Mac 执行 `flutter run -d macos`。Mac 双架构 Release 还需同工具链的 ARM/Intel Rust 目标，见[测试指南](docs/acceptance/TESTING.md)。本机 Mac Release 已构建并部分实测；iOS 尚未编译。
- 接口代码已生成并纳入版本库。仅在改动 `rust/src/api.rs` 后运行 `make bridge`。新机先安装 `cargo install --locked flutter_rust_bridge_codegen@2.13.0 cargo-expand@1.0.131`。检索逻辑修改位置为 `crates/songguo-core/src/lib.rs`。
- 新增样片只使用可分发短片，其他文件即使被 Git 忽略也可能被 Flutter 打包。个人记录置于 `private/`，不得保存真实凭据。生产签名和正式包名待确认。
