# V2Do

> 语音速记 → 待办事项。长按右 ⌥ 说话，松开后自动出现在系统「提醒事项」里。

```
长按右 ⌥ ──→ 录音（菜单栏变红 + 底部悬浮窗显示电平/时长）
   松开 ──→ 本地转文字（SpeechAnalyzer，离线）
        ──→ Claude Haiku 解析（拆多条 / 换算相对时间 / 判断优先级）
        ──→ 写入系统提醒事项
        ──→ 系统通知确认（可一键撤销）
```

## 安装

要求 macOS 26+（依赖 SpeechAnalyzer 本地听写）。

```bash
git clone https://github.com/realruian/v2do.git && cd v2do
python3 make_icon.py        # 生成 app 图标（仅首次）
./build_app.sh
ditto dist/V2Do.app /Applications/V2Do.app
open /Applications/V2Do.app
```

首次运行按提示授权：**麦克风**、**提醒事项**、**辅助功能**（全局按键监听）。

## 配置

正常 Dock app，启动后弹出主窗口，直接在窗口里填 **API Key / 模型 / 提醒列表**，点保存即生效。关掉窗口后 app 常驻后台（快捷键仍有效），点 Dock 图标随时再打开。

配置存储在 `~/.config/v2do/config.json`，手动编辑也可以，改完即生效无需重启。API Key 每次解析成本约 ¥0.001。

## 特性

- **完全本地的语音识别**：录音不出本机，只有转写后的文字发给 Claude
- **相对时间换算**：「明天下午三点提醒我给房东打电话」→ due 自动算成绝对时间
- **多事项拆分**：一段话说了三件事就生成三条待办
- **断网降级**：LLM 调不通时原文直接进提醒事项，信息不丢
- **误触保护**：录音 < 0.5 秒自动丢弃；短按触发键不触发
- **触发键可配置**：右 ⌥ / 右 ⌘ / 右 ⌃ / 左 ⌃，设置里切换即时生效
- **可隐藏 Dock 或菜单栏图标**、登录自启、菜单栏周统计（本周创建/完成）

## 已知限制

- 自签名分发：首次打开需右键选「打开」绕过 Gatekeeper（未做 Apple 公证）
- 中转平台兼容：API 地址支持 Anthropic 原生格式（`/v1/messages`）的中转站（如 AIHubMix）；纯 OpenAI 格式的网关暂不支持

## 从源码构建

```bash
python3 make_icon.py   # 生成图标（assets/glyph.svg 可替换成任意 SVG 自定义）
./build_app.sh         # 编译 + 签名 → dist/V2Do.app
./make_dmg.sh          # 打包安装镜像 → dist/V2Do-x.y.z.dmg
```

依赖：macOS 26+、Xcode 26 命令行工具、Python 3 + Pillow（仅生成图标用）。

## License

[MIT](LICENSE)
