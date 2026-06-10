import AppKit
import AVFoundation
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var mainWindow: NSWindow?
    private var statsMenuItem: NSMenuItem?
    private var usageMenuItem: NSMenuItem?
    private let stats = StatsStore()
    private let hotkey = HotkeyMonitor()
    private let recorder = AudioRecorder()
    private let transcriber = Transcriber()
    private let extractor = TodoExtractor()
    private let reminders = RemindersWriter()
    private lazy var notifications = NotificationManager(remindersWriter: reminders) { [weak self] removedIDs in
        // 撤销时同步从统计里移除，避免周统计虚高
        self?.stats.remove(ids: removedIDs)
    }
    private let hud = RecordingHUD()

    private var config = AppConfig.load()
    /// 处理流水线进行中（防止上一条还没处理完又开始录）
    private var processing = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppConfig.ensureTemplateExists()
        config = AppConfig.load()
        hotkey.option = HotkeyOption.find(config.hotkeyKeyCode)
        setupMainMenu()
        setupStatusItem()
        applyAppearance()
        showMainWindow()
        notifications.setup()

        // 设置页改动即时生效：快捷键 / 图标显隐
        NotificationCenter.default.addObserver(
            forName: .v2doConfigChanged, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.config = AppConfig.load()
                self.hotkey.option = HotkeyOption.find(self.config.hotkeyKeyCode)
                self.applyAppearance()
                self.updateUsageMenuItem()
            }
        }

        recorder.onLevel = { [weak self] level in
            DispatchQueue.main.async { self?.hud.updateLevel(level) }
        }

        hotkey.onHoldBegan = { [weak self] in self?.beginRecording() }
        hotkey.onReleased = { [weak self] in self?.endRecording() }

        // 启动时逐项申请权限
        Task { await requestPermissions() }
    }

    /// 应用 Dock / 菜单栏图标的显隐配置
    private func applyAppearance() {
        // 防呆：两个入口不能同时隐藏（设置页也拦了，这里兜底）
        let hideDock = config.hideDock && !config.hideMenuBar
        let targetPolicy: NSApplication.ActivationPolicy = hideDock ? .accessory : .regular
        if NSApp.activationPolicy() != targetPolicy {
            NSApp.setActivationPolicy(targetPolicy)
            // 切到 accessory 时窗口会失焦，拉回来
            if targetPolicy == .accessory {
                DispatchQueue.main.async { [weak self] in
                    self?.mainWindow?.makeKeyAndOrderFront(nil)
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
        }
        statusItem.isVisible = !(config.hideMenuBar && !config.hideDock)
    }

    /// 点 Dock 图标重新打开主窗口
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { showMainWindow() }
        return true
    }

    /// 关掉窗口后 app 继续常驻后台（快捷键仍然有效）
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    private func showMainWindow() {
        if mainWindow == nil {
            let window = NSWindow(
                contentRect: .zero,
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            window.title = "V2Do"
            window.contentViewController = NSHostingController(rootView: MainView(
                weeklyStats: { [weak self] in
                    guard let self else { return (0, 0) }
                    return self.reminders.completionStatus(for: self.stats.idsThisWeek())
                }
            ))
            window.isReleasedWhenClosed = false
            window.center()
            mainWindow = window
        }
        mainWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - 权限

    private func requestPermissions() async {
        let micGranted = await AudioRecorder.requestMicPermission()
        if !micGranted {
            notifications.notify(title: "缺少麦克风权限", body: "请在系统设置 > 隐私与安全性 > 麦克风中开启")
        }
        do {
            let remindersGranted = try await reminders.requestAccess()
            if !remindersGranted {
                notifications.notify(title: "缺少提醒事项权限", body: "请在系统设置 > 隐私与安全性 > 提醒事项中开启")
            }
        } catch {
            notifications.notify(title: "提醒事项权限申请失败", body: error.localizedDescription)
        }
        // 辅助功能权限（全局按键监听）：未授权时弹系统引导
        let trusted = HotkeyMonitor.ensureAccessibilityPermission()
        if trusted {
            hotkey.start()
        } else {
            // 用户授权后需要重新挂监听；简单起见每 2 秒轮询直到授权
            pollAccessibilityPermission()
        }
    }

    private func pollAccessibilityPermission() {
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
            if AXIsProcessTrusted() {
                timer.invalidate()
                DispatchQueue.main.async { self?.hotkey.start() }
            }
        }
    }

    // MARK: - 录音流水线

    private func beginRecording() {
        guard !processing else { return }
        do {
            try recorder.start()
            hud.show()
            setIcon(.recording)
        } catch {
            notifications.notify(title: "录音启动失败", body: error.localizedDescription)
        }
    }

    private func endRecording() {
        guard let result = recorder.stop() else { return }

        // 误触保护：太短的录音直接丢弃
        guard result.duration >= 0.5 else {
            hud.hide()
            setIcon(.idle)
            try? FileManager.default.removeItem(at: result.url)
            return
        }

        processing = true
        hud.showProcessing()
        setIcon(.processing)

        Task {
            await process(audioURL: result.url)
            hud.hide()
            setIcon(.idle)
            processing = false
        }
    }

    private func process(audioURL: URL) async {
        defer { try? FileManager.default.removeItem(at: audioURL) }

        // 1. 本地转写
        let transcript: String
        do {
            transcript = try await transcriber.transcribe(fileURL: audioURL)
        } catch {
            notifications.notify(title: "语音识别失败", body: error.localizedDescription)
            return
        }

        // 2. LLM 结构化；失败则降级——原文直接进提醒事项，信息不丢
        config = AppConfig.load() // 每次重读，改完配置不用重启
        var todos: [TodoItem]
        do {
            todos = try await extractor.extract(from: transcript, config: config)
        } catch {
            todos = [TodoItem(title: transcript, due: nil, notes: "（AI 解析失败，已保存原文：\(error.localizedDescription)）", priority: nil)]
        }

        guard !todos.isEmpty else {
            notifications.notify(title: "没有识别到待办", body: "转写内容：\(transcript)")
            return
        }

        // 3. 写入提醒事项
        do {
            let ids = try reminders.add(todos, listName: config.listName)
            stats.record(ids: ids)
            notifications.notifySuccess(todos: todos, reminderIDs: ids)
        } catch {
            notifications.notify(title: "写入提醒事项失败", body: error.localizedDescription)
        }
    }

    // MARK: - 主菜单

    /// 纯代码启动的 app 没有主菜单，⌘C/⌘V/⌘X/⌘A 这些快捷键全部依赖
    /// 菜单栏「编辑」菜单做路由——没有它，所有文本框都无法用快捷键粘贴
    private func setupMainMenu() {
        let mainMenu = NSMenu()

        // App 菜单
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(NSMenuItem(
            title: "退出 V2Do",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        ))
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        // 编辑菜单（粘贴的关键）
        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        NSApp.mainMenu = mainMenu
    }

    // MARK: - 菜单栏

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        setIcon(.idle)

        let menu = NSMenu()
        let keyStatus = (config.apiKey?.isEmpty == false) ? "API Key 已配置" : "API Key 未配置"
        let statusLine = NSMenuItem(title: "V2Do — \(keyStatus)", action: nil, keyEquivalent: "")
        statusLine.isEnabled = false
        menu.addItem(statusLine)
        let usageItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        menu.addItem(usageItem)
        usageMenuItem = usageItem
        updateUsageMenuItem()
        menu.addItem(.separator())
        // 周统计行：每次展开菜单时在 menuWillOpen 里刷新
        let statsItem = NSMenuItem(title: "本周：统计中…", action: nil, keyEquivalent: "")
        statsItem.isEnabled = false
        menu.addItem(statsItem)
        statsMenuItem = statsItem
        menu.delegate = self
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "打开 V2Do 窗口", action: #selector(openWindow), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "打开配置文件", action: #selector(openConfig), keyEquivalent: ","))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu
    }

    // MARK: - 菜单栏图标（Remix Icon voiceprint 声纹）

    enum IconState { case idle, recording, processing }

    /// 模板图（跟随菜单栏深浅色自动适配）
    private lazy var idleIcon: NSImage? = Self.bundleIcon("menubar-idle", template: true)
    /// 录音态（红色，非模板）
    private lazy var recordingIcon: NSImage? = Self.bundleIcon("menubar-recording", template: false)

    private static func bundleIcon(_ name: String, template: Bool) -> NSImage? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "png"),
              let image = NSImage(contentsOf: url) else { return nil }
        image.size = NSSize(width: 18, height: 18) // 36px 源图按 @2x 显示
        image.isTemplate = template
        return image
    }

    private func setIcon(_ state: IconState) {
        guard let button = statusItem.button else { return }
        switch state {
        case .idle:
            // swift run 调试时无 bundle，回退 SF Symbol
            button.image = idleIcon ?? templateSymbol("mic")
        case .recording:
            button.image = recordingIcon ?? templateSymbol("mic.fill")
        case .processing:
            button.image = templateSymbol("hourglass")
        }
    }

    private func templateSymbol(_ name: String) -> NSImage? {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "V2Do")
        image?.isTemplate = true
        return image
    }

    @objc private func openConfig() {
        NSWorkspace.shared.open(AppConfig.configFileURL)
    }

    @objc private func openWindow() {
        showMainWindow()
    }

    /// 用法文案跟随快捷键配置
    private func updateUsageMenuItem() {
        let label = HotkeyOption.find(config.hotkeyKeyCode).label
        usageMenuItem?.title = "用法：长按\(label)说话，松开生成待办"
    }

    /// 每次展开菜单栏菜单时刷新周统计
    func menuWillOpen(_ menu: NSMenu) {
        let ids = stats.idsThisWeek()
        let status = reminders.completionStatus(for: ids)
        statsMenuItem?.title = "本周：创建 \(status.existing) 条 · 已完成 \(status.completed) 条"
    }
}
