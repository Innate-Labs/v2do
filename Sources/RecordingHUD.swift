import AppKit

/// 录音时的悬浮指示窗：屏幕底部居中，显示状态文案 + 时长 + 电平条
final class RecordingHUD {
    private var panel: NSPanel?
    private var statusLabel: NSTextField?
    private var durationLabel: NSTextField?
    private var levelBar: LevelBarView?
    private var timer: Timer?
    private var startedAt: Date?

    func show() {
        if panel == nil { buildPanel() }
        startedAt = Date()
        statusLabel?.stringValue = "正在录音，松开右 ⌥ 完成"
        durationLabel?.stringValue = "0.0s"
        levelBar?.isHidden = false
        position()
        panel?.orderFrontRegardless()

        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self, let started = self.startedAt else { return }
            self.durationLabel?.stringValue = String(format: "%.1fs", Date().timeIntervalSince(started))
        }
    }

    /// 切到「处理中」状态（转写 + LLM 期间）
    func showProcessing() {
        statusLabel?.stringValue = "正在生成待办…"
        durationLabel?.stringValue = ""
        levelBar?.isHidden = true
        timer?.invalidate()
        timer = nil
    }

    func hide() {
        timer?.invalidate()
        timer = nil
        startedAt = nil
        panel?.orderOut(nil)
    }

    func updateLevel(_ level: Float) {
        levelBar?.level = CGFloat(level)
    }

    private func buildPanel() {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 280, height: 64),
            styleMask: [.nonactivatingPanel, .hudWindow, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let content = NSView(frame: panel.contentRect(forFrameRect: panel.frame))

        let status = NSTextField(labelWithString: "")
        status.font = .systemFont(ofSize: 13, weight: .medium)
        status.frame = NSRect(x: 16, y: 36, width: 200, height: 18)
        content.addSubview(status)

        let duration = NSTextField(labelWithString: "")
        duration.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        duration.textColor = .secondaryLabelColor
        duration.alignment = .right
        duration.frame = NSRect(x: 212, y: 36, width: 52, height: 18)
        content.addSubview(duration)

        let bar = LevelBarView(frame: NSRect(x: 16, y: 14, width: 248, height: 6))
        content.addSubview(bar)

        panel.contentView = content
        self.panel = panel
        self.statusLabel = status
        self.durationLabel = duration
        self.levelBar = bar
    }

    private func position() {
        guard let panel, let screen = NSScreen.main else { return }
        let frame = screen.visibleFrame
        let x = frame.midX - panel.frame.width / 2
        let y = frame.minY + 80
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }
}

/// 简单的圆角电平条
final class LevelBarView: NSView {
    var level: CGFloat = 0 {
        didSet {
            DispatchQueue.main.async { [weak self] in self?.needsDisplay = true }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let track = NSBezierPath(roundedRect: bounds, xRadius: 3, yRadius: 3)
        NSColor.quaternaryLabelColor.setFill()
        track.fill()

        var fillRect = bounds
        fillRect.size.width = bounds.width * max(0.04, min(1, level))
        let fill = NSBezierPath(roundedRect: fillRect, xRadius: 3, yRadius: 3)
        NSColor.systemRed.setFill()
        fill.fill()
    }
}
