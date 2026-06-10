# V2Do

语音速记 → 系统提醒事项。正常 Dock Mac app（有图标 + SwiftUI 配置主窗口，同时保留菜单栏状态指示）：长按右 ⌥ 说话，松开后本地转写（SpeechAnalyzer）→ Claude Haiku 结构化解析 → 写入 Apple 提醒事项 → 系统通知（可撤销）。关窗口不退出，常驻后台。

## 技术栈

- Swift Package（非 Xcode 工程），AppKit 菜单栏 app
- 语音识别：macOS 26 SpeechAnalyzer / SpeechTranscriber（完全本地，zh-CN）
- LLM：Claude Messages API 原生 HTTP（无 Swift SDK），`claude-haiku-4-5`，tool use 强制 JSON（`tool_choice` + `strict: true`）
- 写提醒：EventKit（EKReminder）
- 全局按键：NSEvent global/local monitor 监听 flagsChanged（右 ⌥ keyCode 61），需「辅助功能」权限

## 命令

- 编译验证：`swift build`（每次改代码后必须跑）
- 图标：`python3 make_icon.py` → `Resources/icon.icns`（改图标设计后重跑）
- 打包：`./build_app.sh` → `dist/V2Do.app`
- 安装：`ditto dist/V2Do.app /Applications/V2Do.app`（覆盖前先 `killall V2Do`）
- 运行调试：必须以 .app 形式运行（`open dist/V2Do.app`）。`swift run` 下 UNUserNotificationCenter 会崩（无 bundle），代码里已做降级但权限弹窗行为也不完整

## 配置

`~/.config/v2do/config.json`：`apiKey`（Anthropic API Key）、`model`、`listName`（目标提醒列表，null = 默认列表）。app 每次处理前重读配置，改完不用重启。

## 注意事项

- 纯代码启动的 AppKit app 必须手动挂 `NSApp.mainMenu`（含「编辑」菜单），否则 ⌘V/⌘C/⌘X/⌘A 在所有文本框里都不工作——快捷键经由菜单栏路由，没有菜单就没有快捷键
- 不要在固定尺寸的 NSHostingController 窗口里用 SwiftUI `Form` + `.formStyle(.grouped)`：grouped Form 基于 List/ScrollView，没有内在高度，会整段塌缩成 0 高度（表单直接消失）。用普通 VStack + 手写「标签 + 输入框」行布局，或给 Form 显式 `.frame(height:)`

- 签名用本地自签证书 `V2Do Dev`（登录钥匙串，build_app.sh 自动选用），签名身份固定，重新打包**不会**再丢「辅助功能」授权。如果证书丢失脚本会回退 ad-hoc 并打警告——此时按旧流程 `tccutil reset Accessibility com.ruian.v2do` + 重新勾选
- 统计数据存 `~/.config/v2do/stats.json`（记录创建过的提醒 ID + 时间，保留 90 天），菜单栏周统计基于它 + EventKit 实时查完成状态
- TodoExtractor 的 strict schema：所有 object 必须 `additionalProperties: false`，required 必须列全字段
- 调 LLM 时必须注入当前时间（含星期），否则「明天下午三点」解析不了
- LLM 失败有降级路径：原始转写文本直接写入提醒事项，信息不丢
