import Foundation

/// 配置变更通知（设置页保存后广播，AppDelegate 据此热更新快捷键/图标显隐）
extension Notification.Name {
    static let v2doConfigChanged = Notification.Name("v2doConfigChanged")
}

/// 应用配置：从 ~/.config/v2do/config.json 读取，ANTHROPIC_API_KEY 环境变量兜底
struct AppConfig {
    var apiKey: String?
    /// 解析待办用的模型（速度优先场景，默认 Haiku）
    var model: String = "claude-haiku-4-5"
    /// 目标提醒事项列表名；nil = 系统默认列表
    var listName: String?
    /// API 地址；nil = 官方 https://api.anthropic.com，可填中转平台地址
    var baseURL: String?
    /// 触发键的虚拟键码（默认 61 = 右 Option）
    var hotkeyKeyCode: UInt16 = 61
    /// 隐藏 Dock 图标（accessory 模式）
    var hideDock: Bool = false
    /// 隐藏菜单栏图标
    var hideMenuBar: Bool = false

    static var configFileURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/v2do/config.json")
    }

    static func load() -> AppConfig {
        var config = AppConfig()
        if let data = try? Data(contentsOf: configFileURL),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            config.apiKey = json["apiKey"] as? String
            if let model = json["model"] as? String, !model.isEmpty {
                config.model = model
            }
            config.listName = json["listName"] as? String
            config.baseURL = json["baseURL"] as? String
            if let code = json["hotkeyKeyCode"] as? Int {
                config.hotkeyKeyCode = UInt16(code)
            }
            config.hideDock = json["hideDock"] as? Bool ?? false
            config.hideMenuBar = json["hideMenuBar"] as? Bool ?? false
        }
        // 环境变量兜底（从终端启动调试时方便）
        if config.apiKey == nil || config.apiKey?.isEmpty == true {
            config.apiKey = ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"]
        }
        return config
    }

    /// 整体落盘 + 广播变更（设置页即时生效用）
    func save() {
        var json: [String: Any] = [
            "apiKey": apiKey ?? "",
            "model": model.isEmpty ? "claude-haiku-4-5" : model,
            "hotkeyKeyCode": Int(hotkeyKeyCode),
            "hideDock": hideDock,
            "hideMenuBar": hideMenuBar,
        ]
        json["listName"] = (listName?.isEmpty ?? true) ? NSNull() : listName!
        json["baseURL"] = (baseURL?.isEmpty ?? true) ? NSNull() : baseURL!
        let url = Self.configFileURL
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if let data = try? JSONSerialization.data(
            withJSONObject: json, options: [.prettyPrinted, .sortedKeys]
        ) {
            try? data.write(to: url)
        }
        NotificationCenter.default.post(name: .v2doConfigChanged, object: nil)
    }

    /// 首次运行时生成配置模板，方便用户直接填 key
    static func ensureTemplateExists() {
        let url = configFileURL
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        AppConfig().save()
    }
}
