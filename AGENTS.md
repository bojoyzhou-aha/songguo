# 松果 3.0 仓库协作指引

适用于本仓库。命令在仓库根目录执行。默认用中文说明改动、验证结果和未解决的问题。

## 开始工作

- 先读 `README.md`。用户给了具体任务就按指定范围处理。继续开发时运行 `make next`，从 `docs/todolist.md` 确认任务编号、依赖和对应的验收项。
- 用 `git status -sb`、`git diff`、`git diff --cached` 核对分支和已有修改。需要同步时先 `git fetch origin` 并查看差异。保留他人改动，当前分支可以快进时用 `git merge --ff-only @{upstream}`。
- 设计取舍看 `docs/architecture.md`，验收门槛看 `docs/acceptance.md`，初始实测看 `docs/baseline.md`。判断当前状态时核对代码和对应构建的实测报告。不要把计划中的功能写成已实现。
- 修复缺陷先复现，记录触发条件、预期和实际结果。改动尽量集中在问题所在模块，补能覆盖原故障的回归用例。不要顺带重排无关文件或升级整套依赖。

## 代码边界

手机与电视共用 Android 宿主。Flutter 负责四端界面，Rust 负责片库规则。当前用 `media_kit` 接入 libmpv，最终播放后端由同设备、同片源的实测决定。

| 修改内容 | 入口与约束 |
|---|---|
| 检索与片库 | `crates/songguo-core/src/lib.rs` 维护稳定 ID、筛选和排序。空查询保持原顺序，多词取交集。修改示例片库时对照 `assets/sg3/sg3-tokens.json` 和 `test/bridge_test.dart` 核对海报索引。 |
| Flutter 界面 | `lib/main.dart` 在启动前初始化 Rust。`lib/src/catalog.dart` 通过 `CatalogPage.search` 注入检索。旧响应不得覆盖新结果。清空时恢复片库，重试时保留输入，宽屏下检查遥控器焦点。 |
| 跨语言接口 | 从 `rust/src/api.rs` 修改公开接口。按 `flutter_rust_bridge.yaml` 运行 `make bridge`，审查并一同提交 `lib/src/rust/` 和 `rust/src/frb_generated.rs` 的生成差异。不要手改生成文件。原生库构建入口是 `hook/build.dart`。 |
| 播放 | `lib/src/playback/samples.dart` 用 `SamplesPage.open` 接入候选播放页。`lib/src/playback/mpv_probe.dart` 管理播放器生命周期。媒体字节、解码帧、平台句柄和访问凭据不经过 Dart 与 Rust 的桥接接口。 |

- Flutter 异步回调先确认页面仍挂载、请求或播放器仍是当前实例。退出、失败和切换引擎时取消订阅并释放旧资源。避免旧会话的迟到错误关闭新播放器。
- Android 优先走 MediaCodec Surface。解码器打开或输出失败时最多尝试一次软件解码，并显示回退状态。保留首个失败原因，避免重试循环。
- 沿用 `analysis_options.yaml` 和相邻代码的写法。Dart 用 `dart format`，Rust 用 `cargo fmt --all`。依赖变更时同步审查 `pubspec.lock` 和 `Cargo.lock`。桥接生成器版本与两端依赖保持匹配。

## 按变更选择验证

新环境先按 `README.md` 检查工具版本。优先使用根目录 `Makefile`，它会识别项目内已有的工具链。不要把开发机的绝对路径写入构建配置。

| 范围 | 操作 |
|---|---|
| 文档 | 检查引用路径、命令和任务编号。修改任务清单后用 `make next` 核对顺序，保留 `- [ ] SG-` 格式。 |
| Rust 核心 | `make core` 执行格式检查、Clippy 和工作区测试。 |
| 应用、桥接或工具 | `make check` 覆盖锁定依赖、Rust、Dart、Flutter 和 Python。桥接测试加载本机构建的动态库，单跑 Widget 测试不能覆盖这条路径。 |
| 片库和焦点 | 检查 `test/catalog_test.dart` 与 `test/samples_test.dart`。覆盖手机和宽屏，特别是 1080p、320 dpi 电视对应的 960 × 540 逻辑尺寸。核对首行四张海报、方向键、确定和返回。 |
| Android 构建和播放 | `make apk` 生成 Debug 包，随后 `make verify-apk` 检查 SDK、宿主字节码、签名和对齐。播放变更按 A1 用同一 APK 回归手机 API 28、35、37 与电视模拟器 API 36。 |
| Apple 宿主 | 在 Mac 上准备 Xcode、CocoaPods 和对应 Rust 目标，执行 `make deps`、`flutter devices`。macOS 用 `flutter run -d macos`。iOS 可先用 `flutter build ios --release --no-codesign` 检查编译，真机另配签名并用 `flutter run --profile -d 设备ID` 验证。 |

Android 使用 JDK 21、JVM 17、minSdk 28、compileSdk 与 targetSdk 37。检查 `android/app/build.gradle.kts` 和 `tools/android.sh`，避免工具升级改回模板默认值。Linux 上的 Rust 目标检查仅覆盖相应 crate，Apple 应用的链接、签名、安装和播放分别记录。

## 播放与设备验收

### 模拟器回归

按 `README.md` 准备专用镜像，一次启动一台。启动、测试和关机使用相同的 `API`、`IMAGE37` 或 `TV` 参数。`make smoke TV=1` 仅用于电视模拟器。

复现 SG-01a 时运行 `make emulator API=37`，等待开机后在另一终端运行 `make smoke API=37`。检查 `build/smoke-37/` 中的 `video-1.png` 和 `video-2.png`，再对照播放器、MediaCodec 和 EGL 日志。用 `API=37 bash tools/android.sh stop` 关闭本次启动的模拟器。

系统选片用 `make smoke API=35 SG_PICKER=1`，仅在默认英文 sg35 模拟器上执行。选片回归须确认松果自己的播放页、进度和画面，避免误用系统文件管理器预览。Apple 授权和 Android 文件描述符在播放器停止后释放。

区分截屏失败、解码失败和输出黑屏。尺寸回调与进度推进都可能早于解码错误。保留 `tools/smoke_android.py` 的亮度、饱和度和帧差检查，不能仅凭进度判定播放成功。

### 硬件实测

- **实体电视从安装到收尾全程禁用 ADB**。先读 `docs/acceptance/tv/README.md`，核对独立包名和构建身份，不覆盖、卸载或清理旧版。通过批准的非 ADB 渠道安装，用已授权且独立于 ADB 的遥控器走可见界面，核对实际屏幕和声音。缺少遥控或取证条件时记录阻塞，按 TV-F03 收尾。
- 实体设备使用可核验的 Profile 或 Release 构建。S0 无声短片只测画面和返回。硬解须有当前会话实际解码器及平台证据。性能 CSV 沿用 `docs/runs.csv` 的列头，每个文件只放一组条件下至少 20 次独立播放。用 `make score CSV=private/runs.csv` 检查数值，保留失败轮次和原始证据。
- 按 `docs/acceptance/README.md` 选择平台及模板，每台设备、每个构建、每轮复测单独归档。记录规范提交号、包版本、样本、结果及证据编号。失败和阻塞保留历史，缺少必测项或证据时保持待验收。

## 提交与交接

- 公开仓库只提交可分发素材和脱敏报告。原始日志、性能 CSV 和私人记录放在仓库外或 `private/`。`pubspec.yaml` 会打包整个 `assets/samples/`，Git 忽略的文件也可能进安装包。不要放入私人影片、令牌、签名材料或个人配置。
- 完成开发任务后按实际证据更新 `docs/todolist.md`，注明验证命令、设备和对应报告。开发入口或验收方式变化时同步维护相关说明。
- 提交前检查 `git diff --cached --check` 和暂存差异，只纳入本次改动。推送后核对远端分支提交号。交接时列明已通过、失败、未运行的检查及原因，分开说明模拟器、真机和发布状态。
