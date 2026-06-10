# V2Do

> 说一句话，待办自动出现。

长按快捷键说话，松开后 AI 自动把你的话变成 macOS 系统「提醒事项」里的待办——拆分事项、换算时间、挂好闹钟，到点提醒、iPhone 自动同步。

```
长按触发键 ──→ 录音（菜单栏变红 + 底部悬浮窗显示电平/时长）
     松开 ──→ 本地转文字（SpeechAnalyzer，完全离线）
          ──→ Claude 解析（拆多条 / 换算相对时间 / 判断优先级）
          ──→ 写入系统「提醒事项」
          ──→ 系统通知确认（可一键撤销）
```

**例子**：按住说"明天中午 12 点提醒我吃饭，对了周五前还要交报销单"，松开两秒后，提醒事项里多了两条——「吃饭」挂着明天 12:00 的闹钟、「交报销单」挂着周五的。

## 安装

**方式一：下载安装包（推荐）**

1. 从 [Releases](https://github.com/realruian/v2do/releases) 下载最新的 `V2Do-x.y.z.dmg`
2. 双击挂载，把 V2Do 拖进 Applications 文件夹
3. **首次打开请右键 →「打开」**（自签名应用，双击会被 Gatekeeper 拦截）

**方式二：从源码构建**

```bash
git clone https://github.com/realruian/v2do.git && cd v2do
python3 make_icon.py   # 生成图标（需 pip install pillow；assets/glyph.svg 可换成任意 SVG）
./build_app.sh         # 编译 + 签名 → dist/V2Do.app
./make_dmg.sh          # 可选：打包安装镜像 → dist/V2Do-x.y.z.dmg
ditto dist/V2Do.app /Applications/V2Do.app && open /Applications/V2Do.app
```

**系统要求**：macOS 26+（本地语音转写依赖系统 SpeechAnalyzer 新 API）。

## 首次配置

启动后主页就是引导：把状态区的几个红灯逐个点绿即可。

1. **授权三个权限**：麦克风、提醒事项（自动弹窗），辅助功能（点「去设置」手动勾选——全局快捷键依赖它）
2. **填 API Key**：设置页粘贴你的 Anthropic API Key；用中转平台（如 AIHubMix）则同时填「API 地址」
3. 主页的「AI」状态灯变绿即配置成功（失败时会直接显示原因）

| 设置项 | 说明 |
|---|---|
| API Key | 官方 `sk-ant-` key，或 Anthropic 格式中转平台的 key |
| API 地址 | 留空 = 官方 `api.anthropic.com`；中转平台填如 `https://aihubmix.com` |
| 模型 | 默认 Haiku 4.5（最快最省，单次解析 < ¥0.01）；可选 Sonnet / Opus / Fable |
| 触发键 | 右 ⌥ / 右 ⌘ / 右 ⌃ / 左 ⌃，切换即时生效 |
| 提醒列表 | 留空 = 系统默认列表 |

## 特性

- **完全本地的语音识别**：录音不出本机，只有转写后的文字发给 LLM
- **相对时间换算**：「明天下午三点」「周五之前」「半小时后」自动算成绝对时间并挂闹钟
- **多事项拆分**：一段话说了三件事就生成三条待办
- **断网降级**：AI 调不通时原文直接进提醒事项，信息不丢，备注里写明原因
- **一键撤销**：识别错了点通知上的「撤销」，刚建的待办全部删除
- **误触保护**：录音 < 0.5 秒自动丢弃；短按触发键完全不干扰正常输入
- **系统原生集成**：写入 Apple 提醒事项，到点提醒 / Siri / iCloud 跨设备同步全部白送
- **常驻而不打扰**：可隐藏 Dock 或菜单栏图标、登录自启、菜单栏看本周创建/完成统计

## 技术栈

| 层 | 实现 |
|---|---|
| 桌面壳 | Swift Package + AppKit/SwiftUI，无 Xcode 工程依赖 |
| 全局快捷键 | NSEvent 全局监听 flagsChanged（修饰键长按） |
| 语音转文字 | macOS 26 SpeechAnalyzer / SpeechTranscriber（离线，中文） |
| LLM 解析 | Claude Messages API（tool use 强制 JSON 输出），URLSession 原生调用 |
| 待办写入 | EventKit（EKReminder） |
| 通知 | UserNotifications（带撤销 action） |

## 已知限制

- 自签名分发：首次打开需右键选「打开」绕过 Gatekeeper（未做 Apple 公证）
- 中转平台兼容：API 地址需支持 Anthropic 原生格式（`/v1/messages`）；纯 OpenAI 格式网关暂不支持
- 转写语言目前固定中文（zh-CN），多语言在路上

## License

[MIT](LICENSE)
