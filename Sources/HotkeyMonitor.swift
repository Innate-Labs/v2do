import AppKit

/// 可选触发键：单修饰键长按最像「对讲机」，且不干扰正常输入
struct HotkeyOption: Identifiable, Equatable {
    let keyCode: UInt16
    let flag: NSEvent.ModifierFlags
    /// 设置下拉里的名称
    let label: String
    /// 主页键帽上的大符号
    let symbol: String

    var id: UInt16 { keyCode }

    static let all: [HotkeyOption] = [
        HotkeyOption(keyCode: 61, flag: .option, label: "右 Option", symbol: "⌥"),
        HotkeyOption(keyCode: 54, flag: .command, label: "右 Command", symbol: "⌘"),
        HotkeyOption(keyCode: 62, flag: .control, label: "右 Control", symbol: "⌃"),
        HotkeyOption(keyCode: 59, flag: .control, label: "左 Control", symbol: "⌃"),
    ]

    /// 按键码查找，找不到回退默认（右 Option）
    static func find(_ keyCode: UInt16) -> HotkeyOption {
        all.first { $0.keyCode == keyCode } ?? all[0]
    }

    static func == (lhs: HotkeyOption, rhs: HotkeyOption) -> Bool {
        lhs.keyCode == rhs.keyCode
    }
}

/// 修饰键长按监听器（对讲机式交互）
///
/// - 按下触发键超过阈值（250ms）→ 触发 onHoldBegan（开始录音）
/// - 松开 → 触发 onReleased（结束录音）
/// - 短按（< 阈值）不触发任何动作，不干扰正常输入
///
/// 依赖「辅助功能」权限监听全局按键。
final class HotkeyMonitor {
    /// 当前触发键（可热切换）
    var option: HotkeyOption = HotkeyOption.all[0]
    /// 长按判定阈值
    private let holdThreshold: TimeInterval = 0.25

    var onHoldBegan: (() -> Void)?
    var onReleased: (() -> Void)?

    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var pendingHold: DispatchWorkItem?
    private var holdActive = false

    /// 检查并申请辅助功能权限（带系统弹窗引导）
    static func ensureAccessibilityPermission() -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    func start() {
        // 全局监听（其他 app 在前台时）+ 本地监听（自己在前台时），两者都要装
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.handle(event)
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.handle(event)
            return event
        }
    }

    func stop() {
        if let m = globalMonitor { NSEvent.removeMonitor(m) }
        if let m = localMonitor { NSEvent.removeMonitor(m) }
        globalMonitor = nil
        localMonitor = nil
    }

    private func handle(_ event: NSEvent) {
        guard event.keyCode == option.keyCode else { return }
        let isPressed = event.modifierFlags.contains(option.flag)

        if isPressed {
            // 按下：起一个延迟任务，超过阈值仍未松开才算「长按」
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.holdActive = true
                self.onHoldBegan?()
            }
            pendingHold = work
            DispatchQueue.main.asyncAfter(deadline: .now() + holdThreshold, execute: work)
        } else {
            // 松开：短按则取消延迟任务；长按中则结束
            pendingHold?.cancel()
            pendingHold = nil
            if holdActive {
                holdActive = false
                onReleased?()
            }
        }
    }
}
