import AppKit

/// 录音时的悬浮指示器：屏幕底部居中的深色毛玻璃胶囊
/// 录音中：红色麦克风 + 实时滚动波形 + 等宽计时；处理中：spinner + 文案
final class RecordingHUD {
    private enum Metrics {
        static let width: CGFloat = 240
        static let height: CGFloat = 44
    }

    private var panel: NSPanel?
    private var recordingContainer: NSView?
    private var processingContainer: NSView?
    private var durationLabel: NSTextField?
    private var waveform: WaveformView?
    private var spinner: NSProgressIndicator?
    private var timer: Timer?
    private var startedAt: Date?

    // MARK: - 对外接口

    func show() {
        if panel == nil { buildPanel() }
        guard let panel else { return }

        // 复位到「录音中」状态
        startedAt = Date()
        durationLabel?.stringValue = "0.0s"
        recordingContainer?.isHidden = false
        recordingContainer?.alphaValue = 1
        processingContainer?.isHidden = true
        processingContainer?.alphaValue = 0
        spinner?.stopAnimation(nil)
        waveform?.reset()
        waveform?.start()

        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self, let started = self.startedAt else { return }
            self.durationLabel?.stringValue = String(format: "%.1fs", Date().timeIntervalSince(started))
        }

        // 出场：从下方 10pt 上滑 + 淡入
        let target = targetOrigin(for: panel)
        panel.setFrameOrigin(NSPoint(x: target.x, y: target.y - 10))
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        panel.invalidateShadow()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.28
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
            panel.animator().setFrameOrigin(target)
        }
    }

    /// 切到「处理中」状态（转写 + LLM 期间）：波形和计时交叉淡出，换成 spinner + 文案
    func showProcessing() {
        timer?.invalidate()
        timer = nil
        waveform?.stop()
        spinner?.startAnimation(nil)
        processingContainer?.isHidden = false
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.2
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            recordingContainer?.animator().alphaValue = 0
            processingContainer?.animator().alphaValue = 1
        }
    }

    func hide() {
        timer?.invalidate()
        timer = nil
        startedAt = nil
        waveform?.stop()
        guard let panel, panel.isVisible else { return }

        // 退场：轻微下沉 + 淡出，结束后真正移出屏幕
        let origin = panel.frame.origin
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.2
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
            panel.animator().setFrameOrigin(NSPoint(x: origin.x, y: origin.y - 8))
        }, completionHandler: { [weak self] in
            panel.orderOut(nil)
            panel.alphaValue = 1
            self?.spinner?.stopAnimation(nil)
        })
    }

    func updateLevel(_ level: Float) {
        waveform?.push(CGFloat(level))
    }

    // MARK: - 搭建

    private func buildPanel() {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: Metrics.width, height: Metrics.height),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        // 不要强制外观：液态玻璃自适应明暗（浅背景浅玻璃深文字，反之亦然），
        // 内容统一用 labelColor 等语义色跟随翻转。.vibrantDark 这类旧 vibrancy 外观会让玻璃降级成灰块
        // macOS 26 液态玻璃（Liquid Glass）胶囊底，自带边缘高光和折射，不需要手动描边
        let glass = NSGlassEffectView(frame: NSRect(x: 0, y: 0, width: Metrics.width, height: Metrics.height))
        glass.cornerRadius = Metrics.height / 2

        // 玻璃的内容必须挂 contentView（玻璃会把内容合成在折射层之上），不能直接 addSubview
        let content = NSView(frame: NSRect(x: 0, y: 0, width: Metrics.width, height: Metrics.height))
        content.addSubview(buildRecordingContainer())
        content.addSubview(buildProcessingContainer())
        glass.contentView = content

        panel.contentView = glass
        self.panel = panel
    }

    /// 录音中：🎙(红) + 波形 + 计时
    private func buildRecordingContainer() -> NSView {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: Metrics.width, height: Metrics.height))

        let mic = NSImageView(frame: NSRect(x: 16, y: 13, width: 18, height: 18))
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        mic.image = NSImage(systemSymbolName: "mic.fill", accessibilityDescription: "录音中")?
            .withSymbolConfiguration(config)
        mic.contentTintColor = .systemRed
        container.addSubview(mic)

        let duration = NSTextField(labelWithString: "0.0s")
        duration.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        duration.textColor = .labelColor
        duration.alignment = .right
        duration.frame = NSRect(x: Metrics.width - 16 - 46, y: 14, width: 46, height: 16)
        container.addSubview(duration)

        let wave = WaveformView(frame: NSRect(x: 44, y: 12, width: duration.frame.minX - 10 - 44, height: 20))
        container.addSubview(wave)

        recordingContainer = container
        durationLabel = duration
        waveform = wave
        return container
    }

    /// 处理中：spinner + 文案，整体水平居中
    private func buildProcessingContainer() -> NSView {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: Metrics.width, height: Metrics.height))
        container.isHidden = true
        container.alphaValue = 0

        let label = NSTextField(labelWithString: "正在生成待办…")
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = .labelColor
        label.sizeToFit()

        let spinnerSize: CGFloat = 16
        let gap: CGFloat = 8
        let totalWidth = spinnerSize + gap + label.frame.width
        let startX = (Metrics.width - totalWidth) / 2

        let indicator = NSProgressIndicator(frame: NSRect(
            x: startX, y: (Metrics.height - spinnerSize) / 2, width: spinnerSize, height: spinnerSize
        ))
        indicator.style = .spinning
        indicator.controlSize = .small
        indicator.isIndeterminate = true
        indicator.isDisplayedWhenStopped = false
        container.addSubview(indicator)

        label.setFrameOrigin(NSPoint(
            x: startX + spinnerSize + gap,
            y: (Metrics.height - label.frame.height) / 2
        ))
        container.addSubview(label)

        processingContainer = container
        spinner = indicator
        return container
    }

    private func targetOrigin(for panel: NSPanel) -> NSPoint {
        guard let screen = NSScreen.main else { return .zero }
        let frame = screen.visibleFrame
        return NSPoint(x: frame.midX - panel.frame.width / 2, y: frame.minY + 80)
    }
}

/// 实时滚动波形：最新电平从右侧推入，向左滚动，带衰减平滑
final class WaveformView: NSView {
    private let barWidth: CGFloat = 3
    private let barGap: CGFloat = 2

    private var history: [CGFloat] = []
    private var latestLevel: CGFloat = 0   // 音频线程喂进来的最新值
    private var displayLevel: CGFloat = 0  // 带衰减的显示值，避免一抽一抽
    private var timer: Timer?

    private var barCount: Int {
        Int((bounds.width + barGap) / (barWidth + barGap))
    }

    /// 外部喂电平（0~1），主线程调用
    func push(_ level: CGFloat) {
        latestLevel = max(0, min(1, level))
    }

    /// 以固定 20Hz 推进滚动，保证滚速均匀（音频回调约 10Hz 且不均匀）
    func start() {
        stop()
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            guard let self else { return }
            // 上升立即跟随，下降按比例衰减，视觉上更顺滑
            self.displayLevel = max(self.latestLevel, self.displayLevel * 0.8)
            self.history.append(self.displayLevel)
            if self.history.count > self.barCount {
                self.history.removeFirst(self.history.count - self.barCount)
            }
            self.needsDisplay = true
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func reset() {
        history = []
        latestLevel = 0
        displayLevel = 0
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        // 最新的柱子贴右边，往左依次是历史
        let step = barWidth + barGap
        for (offset, level) in history.reversed().enumerated() {
            let x = bounds.maxX - barWidth - CGFloat(offset) * step
            if x < bounds.minX { break }
            let height = max(2, level * bounds.height)
            let rect = NSRect(x: x, y: (bounds.height - height) / 2, width: barWidth, height: height)
            // 用 labelColor 跟随玻璃明暗自动翻转；音量越大越实，给波形一点呼吸感
            NSColor.labelColor.withAlphaComponent(0.45 + 0.5 * level).setFill()
            NSBezierPath(roundedRect: rect, xRadius: barWidth / 2, yRadius: barWidth / 2).fill()
        }
    }
}
