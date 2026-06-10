import SwiftUI
import ServiceManagement

/// 设置页：macOS 系统设置同款分组样式（Form grouped），所有修改即时生效（HIG 规范，无保存按钮）
/// 注意：grouped Form 必须给显式高度，否则在固定尺寸窗口里塌缩成 0
struct SettingsView: View {
    @State private var apiKey = ""
    @State private var model = "claude-haiku-4-5"
    @State private var listName = ""
    @State private var baseURL = ""
    @State private var hotkeyCode: UInt16 = 61
    @State private var hideDock = false
    @State private var hideMenuBar = false
    @State private var launchAtLogin = false
    /// 初始加载完成前不触发保存（避免 onAppear 赋值引发一轮空保存）
    @State private var loaded = false

    /// 可选模型（2026-06 自 platform.claude.com 模型目录）
    private static let modelOptions: [(id: String, label: String)] = [
        ("claude-haiku-4-5", "Haiku 4.5 — 最快最省，推荐"),
        ("claude-sonnet-4-6", "Sonnet 4.6 — 速度智能均衡"),
        ("claude-opus-4-8", "Opus 4.8 — 复杂任务"),
        ("claude-fable-5", "Fable 5 — 旗舰"),
    ]

    /// 配置文件里手填了列表外的模型时，附加显示避免 Picker 选不中
    private var effectiveOptions: [(id: String, label: String)] {
        if Self.modelOptions.contains(where: { $0.id == model }) {
            return Self.modelOptions
        }
        return Self.modelOptions + [(model, "\(model)（自定义）")]
    }

    var body: some View {
        Form {
            Section("AI 服务") {
                SecureField("API Key", text: $apiKey, prompt: Text("sk-ant-...（官方）或中转平台 key"))
                TextField("API 地址", text: $baseURL, prompt: Text("留空 = 官方 api.anthropic.com"))
                Picker("模型", selection: $model) {
                    ForEach(effectiveOptions, id: \.id) { option in
                        Text(option.label).tag(option.id)
                    }
                }
            }

            Section("快捷键") {
                Picker("触发键", selection: $hotkeyCode) {
                    ForEach(HotkeyOption.all) { option in
                        Text("\(option.symbol) \(option.label)").tag(option.keyCode)
                    }
                }
                .pickerStyle(.menu)
            }

            Section("待办") {
                TextField("提醒列表", text: $listName, prompt: Text("留空 = 系统默认列表"))
            }

            Section {
                Toggle("登录时自动启动", isOn: $launchAtLogin)
                Toggle("隐藏 Dock 图标", isOn: $hideDock)
                    .disabled(hideMenuBar)
                Toggle("隐藏菜单栏图标", isOn: $hideMenuBar)
                    .disabled(hideDock)
            } header: {
                Text("通用")
            } footer: {
                Text("Dock 图标与菜单栏图标至少保留一个，否则将没有入口打开本窗口")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                HStack {
                    Button("打开配置文件") {
                        NSWorkspace.shared.open(AppConfig.configFileURL)
                    }
                    Spacer()
                    Text("所有修改即时生效")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .formStyle(.grouped)
        .frame(height: 470)
        .onAppear(perform: load)
        .onChange(of: apiKey) { persist() }
        .onChange(of: model) { persist() }
        .onChange(of: listName) { persist() }
        .onChange(of: baseURL) { persist() }
        .onChange(of: hotkeyCode) { persist() }
        .onChange(of: hideDock) { persist() }
        .onChange(of: hideMenuBar) { persist() }
        .onChange(of: launchAtLogin) { _, newValue in
            setLaunchAtLogin(newValue)
        }
    }

    private func load() {
        let config = AppConfig.load()
        apiKey = config.apiKey ?? ""
        model = config.model
        listName = config.listName ?? ""
        baseURL = config.baseURL ?? ""
        hotkeyCode = config.hotkeyKeyCode
        hideDock = config.hideDock
        hideMenuBar = config.hideMenuBar
        launchAtLogin = SMAppService.mainApp.status == .enabled
        // 下一个 runloop 再打开保存开关，避免上面的赋值触发 onChange 保存
        DispatchQueue.main.async { loaded = true }
    }

    /// 即时落盘 + 广播（AppDelegate 收到后热更新快捷键/图标显隐）
    private func persist() {
        guard loaded else { return }
        var config = AppConfig()
        config.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        config.model = trimmedModel.isEmpty ? "claude-haiku-4-5" : trimmedModel
        config.listName = listName.trimmingCharacters(in: .whitespacesAndNewlines)
        config.baseURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        config.hotkeyKeyCode = hotkeyCode
        config.hideDock = hideDock
        config.hideMenuBar = hideMenuBar
        config.save()
    }

    /// 注册/注销登录项（SMAppService 要求 app 位于 /Applications）
    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            // 失败则把开关恢复为真实状态
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}
