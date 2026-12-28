# 松果 3.0 · 开发入口

**下一项是 SG-02，在索尼电视和 iPhone 上验证本地选片与播放。** Android 手机 API 28、35、37 和电视 API 36 模拟器通过样片回归。Android 17 上的黑屏由软件回退恢复，尚无真机硬解证据。当前用 Flutter 共享界面、Rust 处理检索，`media_kit` 接入 libmpv。最终引擎待同设备对比后确定。

## 体验 0.2.0 测试数据

打开「家里的资源」→「载入测试数据」。返回首页进入「我的片库」「直播」或「松果助手」。数据包含 11 个点播版本、6 个模拟频道、2 个模拟搜索站和字幕服务，所有画面使用同一段 12 秒无声短片。无需账号。测试服务只在本机运行。

- 找片时可输入或说「找海岸来信」「电视剧那个」「第二集」「第二个」。每轮核对转写再确认。继续说「别播放」检查取消，或选择具体版本后说「播放」。指令解析在本机完成，系统语音识别可能联网。
- 真实接入和验收步骤见[来源配置与测试数据](docs/sources.md)。支持只读 SMB、FTP，导入 JSON 或 M3U，配置 XMLTV、搜索站与在线字幕。仅使用自己有权访问的内容。当前会话结束后需重新接入，设备保留分版本续播点。
- 开发包不附带商业视频源、平台账号和直播授权。真实 SMB 设备、真实频道、付费平台、语音遥控器以及真机有声多轨播放仍需专项验证。

## 分平台硬件验收

[验收说明与报告归档](docs/acceptance/README.md) · [Mac](docs/acceptance/macos/README.md) · [iPhone](docs/acceptance/ios/README.md) · [Android 手机](docs/acceptance/android/README.md)

[松果 3 实体电视硬件验收说明](docs/acceptance/tv/README.md) · **待实测**。在实体电视上使用独立于 ADB 的远程遥控器操作，以实屏画面和声音取证。模拟器回归、手机运行和投屏到电视均不能代替本项。

## Android 兼容范围

| 项目 | 版本 |
|---|---|
| Gradle 运行环境 | JDK 21 |
| Java 与 Kotlin 字节码 | JVM 17，class 主版本 61 |
| 最低版本 | Android 9，API 28 |
| 编译与目标版本 | Android 17，compileSdk 37，targetSdk 37 |
| 工具链 | Android Gradle 插件 9.3.1，Gradle 9.5.0，Build Tools 37.0.0 |

手机和电视共用一个 APK。当前开发版本为 `0.2.0+2`。最低版本和目标版本固定在 `android/app/build.gradle.kts`，升级 Flutter 时不跟随模板默认值变更。

## 从这里继续

进入含 `Makefile` 的目录。开发顺序见 `docs/todolist.md`，验收条件见 `docs/acceptance.md`，设备实测见 `docs/baseline.md`，模块和设计决策见 `docs/architecture.md`。

```bash
make next
make check
```

- `make next` 读取第一条未完成任务。`make check` 运行格式、静态检查、Rust、Flutter、跨语言和验收脚本测试。首次会获取锁定依赖。
- 打开应用后，输入“海”会显示《海岸来信》《星海以外》，输入“海 电影”只保留《星海以外》。6 部示例作品只提供剧照和基本信息。⌘K 或 Ctrl+K 聚焦检索，提交后用方向键浏览结果，确定键打开详情，返回恢复原卡片。
- 在右上角“播放测试”里选 `sg-smoke.mp4` 观看 12 秒无声测试图案，或点“打开本地视频”调用系统文件选择器。播放时用暂停按钮、空格或遥控器确定键切换播放，拖动进度条定位，左右键每次跳转 10 秒。
- 每次完成一项，在任务清单勾选并附上命令、设备、结果和证据。硬解验收必须附实际解码器及平台证据。模拟器只用于功能回归。

## SG-01a 回归方法

启动下方的专用 Android 17 模拟器，运行 `make smoke API=37`，另一套镜像追加 `IMAGE37=37.2`。查看 `build/smoke-37/` 或 `build/smoke-37.2/` 下的 `video-1.png` 和 `video-2.png`。保留动态测试图的像素检查。遇到黑屏时同时核对 MediaCodec、播放器和画面输出日志，进度启动不能证明画面可见。

## SG-02 真机验证

1. 按 [TV 硬件实测流程](docs/acceptance/tv/README.md) 核实新旧包身份和远程遥控条件。满足前置条件后在索尼电视通过非 ADB 渠道安装 Profile 或 Release 包，用遥控器播放内置短片，核对动态画面与两次返回。
2. 在 Mac 上按“新环境准备”配置工具链。先用 `flutter build ios --release --no-codesign` 验证编译，再设置开发签名并在 iPhone 上运行。另用 `flutter run -d macos` 检查文件选择和沙箱权限。
3. 在索尼电视和 iPhone 上分别验证系统选片、取消、重新选择另一部有声文件、暂停、拖动、退出及撤权后重新选择。电视若缺少系统文件选择器，记录设备和提示，保留 A2 待验收。按平台模板分别归档。

下一次开发会话可以直接使用下面的指令。

> 在松果工程运行 make next，核对 docs/todolist.md 的用例差距和 docs/baseline.md。继续 SG-02，优先解决真实设备上的单文件选择和播放问题。按 A2 分别记录设备、构建、授权、画面、声音和解码器证据。没有真机时保持实测待验收，补可自动验证的缺口。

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

在默认英文 `sg35` 镜像上运行 `make smoke API=35 SG_PICKER=1` 可验证系统选片。脚本临时将内置短片放入模拟器下载目录，检查取消、重选、实际画面、暂停、拖动和返回，再删除测试副本。追加 `SG_LIBRARY=1` 可同轮验证测试片库、季集版本、双语字幕、字幕偏移、续播、连续换台和节目单。

以下设备命令仅用于开发调试，禁止用于 TV 硬件验收。连接已授权的 Android 真机后用 `bash tools/android.sh devices` 查设备 ID，再用 `make run DEVICE=设备ID` 启动 Profile 构建。正式测量前核对构建类型。调试包的耗时不可作为性能基线。

## 新环境准备

- 本次验证使用 Flutter 3.50.4、Dart 3.14.4、Rust 1.100.0、JDK 21、Python 3.11 和 Make。先确保 Flutter 与 rustup 可用，运行 `rustup toolchain install 1.100.0 --profile minimal --component rustfmt,clippy`。在新环境中将该工具链用于本项目。模拟器画面校验需要 Python 的 Pillow。
- 在 Linux x86_64 上按需要运行 `make android-setup API=28`、`make android-setup API=35`、`make android-setup API=37` 或 `make android-setup TV=1`。首次按需确认组件许可。脚本使用 SDK 包 `platforms;android-37.0` 和 Build Tools 37.0.0，另保留插件依赖的 SDK 36 和 Build Tools 36.0.0。NDK 28.2.13676358 和 CMake 3.22.1 见 `tools/android.sh`。SDK 与模拟器缓存不随源码分发。
- iPhone 与 macOS 需要 Mac、Xcode、对应目标工具链及插件所需的 CocoaPods。先运行 `make deps` 和 `flutter devices`。iPhone 用 Xcode 设置开发签名，再执行 `flutter run --profile -d 设备ID`，Mac 执行 `flutter run -d macos`。两端尚未在本机编译。
- 接口代码已生成并纳入版本库。仅在改动 `rust/src/api.rs` 后运行 `make bridge`。新机先安装 `cargo install --locked flutter_rust_bridge_codegen@2.13.0 cargo-expand@1.0.131`。示例检索和文件名解析分别位于 `crates/songguo-core/src/lib.rs` 和 `crates/songguo-core/src/library.rs`。接入来源和助手位于 `lib/src/library/`。
- 新增样片只使用可分发短片，其他文件即使被 Git 忽略也可能被 Flutter 打包。个人记录置于 `private/`，不得保存真实凭据。生产签名和正式包名待确认。
