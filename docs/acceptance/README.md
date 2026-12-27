# 松果 3 · 分平台硬件验收

[通用验收标准](../acceptance.md) · [工程回归基线](../baseline.md) · [性能记录表头](../runs.csv)

各平台独立验收。电视只接受非 ADB 远程遥控的实体电视实测。手机、Mac 和模拟器的结果不能替代电视证据。下列入口指向规范和空白模板，实际结论以各轮报告为准。

| 平台 | 验收说明 | 实测报告目录 | 空白模板 |
|---|---|---|---|
| TV | [TV 说明](tv/README.md) | [历史报告](tv/reports/) | [新建报告](tv/reports/TEMPLATE.md) |
| Mac | [MAC 说明](macos/README.md) | [历史报告](macos/reports/) | [新建报告](macos/reports/TEMPLATE.md) |
| iPhone | [IOS 说明](ios/README.md) | [历史报告](ios/reports/) | [新建报告](ios/reports/TEMPLATE.md) |
| Android 手机 | [AND 说明](android/README.md) | [历史报告](android/reports/) | [新建报告](android/reports/TEMPLATE.md) |

## 如何归档

1. 先确认平台与应用身份。按对应说明和通用标准确定本轮范围，记录验收规范所在 Git 提交号。各平台的说明长期维护，报告按轮次追加。
2. 复制对应的 `reports/TEMPLATE.md` 到本地 `private/` 工作区填写。每台实体设备、每个构建、每轮复测分别记录。文件名用 `YYYY-MM-DD_build-构建号_设备代号_r01.md`，日期按北京时间，设备代号不含序列号。
3. 复测递增轮次，在新报告里链接上一轮和相关缺陷。跨设备接力在两端报告中填写同一个联测编号，分别记录本端观察结果。保留失败和阻塞轮次。
4. 把原始视频、日志、性能 CSV 和私人记录留在仓库外或已忽略的 `private/`。审查并脱敏后，仅将报告副本提交到本平台的 `reports/`。证据可引用受控编号，禁止提交凭据、设备标识、内网地址和私人片名。
5. 更新任务状态时链接具体报告。未测、阻塞、无证据均不可计为通过。缺少必测项时结论保持待验收。模板和模拟器记录不计入硬件实测报告数量。
