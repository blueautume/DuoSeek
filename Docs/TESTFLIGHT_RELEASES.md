# TestFlight 发布记录

## 2026-11-11 · 1.0（3）

- App：DuoSeek／寻朵，App Store Connect ID `6832716130`。
- 平台：iOS（iPhone／iPad）及原生 macOS（Apple 芯片／Intel）。
- 内容：原创折纸 A 图标；iOS 面板最低高度、横屏与辅助功能字号修复；地图标记复用后的数量聚合恢复；Mac 聚合与窄窗口复核。
- 构建：Xcode 27.2，Release，自动签名团队 `A82X46N3WS`；双端 Bundle ID 为 `com.lihao.AtourMap`。
- 元数据：双端声明 `ITSAppUsesNonExemptEncryption = NO`，Mac 补充版权信息。应用使用 Apple 地图／系统服务，不含自实现或第三方加密库。
- 上传：iOS 04:34:31、macOS 04:35:27（北京时间）均收到 `Upload succeeded` / `EXPORT SUCCEEDED`。
- 分发：现有 DuoSeek 内部群组，2 位既有测试员；不新增外部测试群组。
- macOS：Apple 已处理完成并自动加入 DuoSeek 群组，构建 ID `7b8692fe-14e8-490f-a8b1-bad06453686f`。
- iOS：上传成功；持续复核后 Apple 页面仍显示“正在处理”，尚未确认可安装，构建 ID `2e08fb04-778c-4d8c-ba93-8d825ce2014f`。处理完成后由既有自动分发设置加入群组。
- 状态复核期间 App Store Connect 曾间歇出现页面错误；重新从应用列表进入后恢复读取，未发现构建版本 3 的错误提示。iOS 状态截图：`/tmp/DuoSeekTestFlight-1.0-3/testflight-ios-status.jpg`。

归档保存在 `~/Library/Developer/Xcode/Archives/2026-11-11/`：

- `DuoSeek-iOS-1.0-3.xcarchive`
- `DuoSeek-Mac-1.0-3.xcarchive`

上传日志：`/tmp/DuoSeekTestFlight-1.0-3/ios-upload.log`、`/tmp/DuoSeekTestFlight-1.0-3/mac-upload.log`。

导出上传配置：[ExportOptions-TestFlight.plist](../Tools/ExportOptions-TestFlight.plist)。本次上传沿用 Xcode 中已有的开发者账号，不在仓库中保存认证密钥。
