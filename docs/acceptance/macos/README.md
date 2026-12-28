# 松果 3 · macOS 测试入口

[平台索引](../README.md) · [测试指南](../TESTING.md) · [公共用例](../common/README.md) · [Mac 专项用例](cases.md) · [报告模板](reports/TEMPLATE.md) · [历史报告](reports/README.md) · [失败清单](failures/README.md)

**状态：Release 已构建并在 Apple Silicon 实体 Mac 完成部分基础实测，完整验收仍待完成。** 最新为 [2026-12-28 r02 报告](reports/2026-12-28_build-1_mac-m3pro_r02.md)及[独立失败/阻塞清单](failures/2026-12-28_build-1_mac-m3pro_r02.md)，包含输入自动化待人工复核事项；[r01](reports/2026-12-28_build-1_mac-m3pro_r01.md)保留构建失败。本目录只维护 macOS 特殊适配，业务预期引用公共用例。原 MAC-01–06 编号保留，新增 MAC-07–13。用例不是通过报告。

## 项目现状与开测条件

| 项目 | 源码依据 / 开测要求 |
|---|---|
| 宿主身份 | `macos/Runner/Configs/AppInfo.xcconfig`：产品 `songguo`，开发 Bundle ID `dev.songguo.songguo`；实际签名包需再核对 |
| 系统与架构 | Xcode 工程声明最低 macOS 12.0，不等于依赖和实际安装已验证。记录 Mac 型号、芯片、系统完整版本、实际应用/Rust/播放库架构；Apple Silicon 与 Intel 分组 |
| Native Assets | 启动前初始化 Rust；需要 Mac 上完成 Flutter、Rust 与播放依赖编译/链接，不能以 Linux crate 检查代替 |
| 沙箱 | 源配置 Debug/Profile 有 sandbox、allow-jit、network.server，Release 只有 sandbox；仍须审计实包。r02 实际 adhoc Release 含 sandbox 和 get-task-allow，不是正式分发包。当前未声明用户选文件只读和网络客户端权限；系统选片和 SMB 尚未接入，不自行认为已有授权能力 |
| 生命周期 | 当前宿主最后一个窗口关闭即退出应用；重开与退出必须释放播放器。后台播放/休眠恢复策略未完整定义，需开测前确认，不假定自动续播 |
| 待开发 | 系统目录/文件选择、SMB、完整键盘快捷键、字幕及接力等依赖 SG-02–SG-14 |

## 执行组合

先按测试指南完成 `make check`、Mac 构建和构建身份记录，再跑 COM-C01–C06、COM-P01–P04 及专项中当前可执行部分。MAC-01 的目录授权、MAC-02 的完整快捷键、MAC-03 的字幕、MAC-06 的接力等未来断言需单独记录阻塞，不把部分执行记整条通过。

功能开发后，按 [公共映射](../common/README.md)追加对应公共用例及端适配。性能使用实体 Mac 的 Profile/Release；Debug 仅调试，不作为 A3 基线。Profile 和 Release 分别核对权限与实际包，报告不能混用。

## 环境记录与收尾

报告记录 Xcode/Flutter/Rust/播放器版本、构建命令、源码与规范提交号、包校验值、签名/分发渠道、芯片架构、系统版本、窗口逻辑尺寸/缩放、显示器/HDR 模式、音频设备、网络及授权状态。不得上传证书、账号、真实路径或设备序列号。

完成 COM-Q05；Mac 还核对进程退出、无残余声音、源文件未变、临时授权已撤销、显示/音频/休眠设置恢复。接力涉及电视时，电视端遵守 [TV 全程无 ADB 要求](../tv/README.md)。
