import SwiftUI
import AVFoundation
import EventKit
import AppKit

/// 主窗口根视图：主页（产品介绍 + 状态）+ 设置页
struct MainView: View {
    /// 周统计提供者（由 AppDelegate 注入，内部查 StatsStore + EventKit）
    let weeklyStats: () -> (existing: Int, completed: Int)

    var body: some View {
        TabView {
            StatusView(weeklyStats: weeklyStats)
                .tabItem { Label("主页", systemImage: "house") }
            SettingsView()
                .tabItem { Label("设置", systemImage: "gearshape") }
        }
        .frame(width: 480)
        .padding(.top, 8)
    }
}

/// 主页：讲清楚「这是什么、怎么用」，状态检查降级为底部一条细带
struct StatusView: View {
    let weeklyStats: () -> (existing: Int, completed: Int)

    @State private var micOK = false
    @State private var remindersOK = false
    @State private var axOK = false
    @State private var aiState: AIState = .idle
    @State private var stats: (existing: Int, completed: Int) = (0, 0)
    @State private var hotkey: HotkeyOption = HotkeyOption.all[0]

    /// 权限状态轮询（窗口打开期间每 2 秒刷一次，去系统设置勾完回来立即变绿）
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    enum AIState: Equatable {
        case idle, testing, ok
        case fail(String)
    }

    private var allReady: Bool {
        micOK && remindersOK && axOK && aiState == .ok
    }

    var body: some View {
        VStack(spacing: 0) {
            // ── Hero：这是什么 ──
            VStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 56, height: 56)
                Text("说一句话，待办自动出现")
                    .font(.title.weight(.bold))
                Text("AI 听懂你说的事和时间，自动写进 Mac 系统「提醒事项」\n到点提醒、iPhone 同步，全都是系统原生能力")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                // 大号热键提示
                HStack(spacing: 10) {
                    Text("按住")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    KeycapView(symbol: hotkey.symbol, label: hotkey.label)
                    Text("说话")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 8)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 24)
            .padding(.horizontal, 24)
            .padding(.bottom, 20)

            // ── 一个真实例子：说什么 → 得到什么 ──
            VStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "quote.opening")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    Text("明天中午 12 点提醒我吃饭")
                        .font(.system(.body, design: .rounded))
                    Image(systemName: "quote.closing")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                Image(systemName: "arrow.down")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.tertiary)
                // 模拟系统提醒事项里的那条卡片
                HStack(spacing: 10) {
                    Circle()
                        .strokeBorder(Color.orange, lineWidth: 1.5)
                        .frame(width: 18, height: 18)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("吃饭")
                        HStack(spacing: 4) {
                            Image(systemName: "clock")
                                .font(.caption2)
                            Text("明天 12:00 · 提醒事项")
                                .font(.caption)
                        }
                        .foregroundStyle(.orange)
                    }
                    Spacer()
                    Image(systemName: "bell.badge.fill")
                        .foregroundStyle(.tertiary)
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color(nsColor: .controlBackgroundColor))
                        .shadow(color: .black.opacity(0.08), radius: 4, y: 1)
                )
                .frame(maxWidth: 300)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.5))

            // ── 三步说明 ──
            HStack(spacing: 0) {
                stepView(icon: "mic.fill", title: "按住\(hotkey.label)说话", detail: "任何界面都能触发")
                stepArrow
                stepView(icon: "sparkles", title: "AI 解析", detail: "拆事项、算时间")
                stepArrow
                stepView(icon: "checklist", title: "进系统提醒事项", detail: "到点提醒 · 跨设备")
            }
            .padding(.vertical, 18)
            .padding(.horizontal, 24)

            Divider()

            // ── 状态细带：全绿时一行带过，有问题才展开 ──
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 14) {
                    statusDot(ok: micOK, label: "麦克风")
                    statusDot(ok: remindersOK, label: "提醒事项")
                    statusDot(ok: axOK, label: "辅助功能")
                    aiDot
                    Spacer()
                    Text("本周 \(stats.existing) 条 · 完成 \(stats.completed)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                // 仅展开有问题的项
                if !micOK {
                    fixRow(name: "麦克风未授权") { openPrivacyPane("Privacy_Microphone") }
                }
                if !remindersOK {
                    fixRow(name: "提醒事项未授权") { openPrivacyPane("Privacy_Reminders") }
                }
                if !axOK {
                    fixRow(name: "辅助功能未授权（长按右 ⌥ 没反应就是它）") {
                        openPrivacyPane("Privacy_Accessibility")
                    }
                }
                if case .fail(let message) = aiState {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.red)
                        Text("AI 服务：\(message)")
                            .font(.caption)
                            .foregroundStyle(.red)
                            .lineLimit(2)
                            .help(message)
                        Spacer()
                        Button("重测") { testAI() }
                            .controlSize(.small)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .onAppear { refresh(); testAI() }
        .onReceive(timer) { _ in refresh() }
    }

    // MARK: - 子组件

    private func stepView(icon: String, title: String, detail: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundStyle(.tint)
                .frame(height: 22)
            Text(title)
                .font(.callout.weight(.medium))
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var stepArrow: some View {
        Image(systemName: "chevron.right")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.tertiary)
    }

    private func statusDot(ok: Bool, label: String) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(ok ? Color.green : Color.red)
                .frame(width: 7, height: 7)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var aiDot: some View {
        HStack(spacing: 5) {
            switch aiState {
            case .ok: Circle().fill(Color.green).frame(width: 7, height: 7)
            case .fail: Circle().fill(Color.red).frame(width: 7, height: 7)
            case .testing: ProgressView().controlSize(.mini)
            case .idle: Circle().fill(Color.gray).frame(width: 7, height: 7)
            }
            Text("AI")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func fixRow(name: String, fix: @escaping () -> Void) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.red)
            Text(name)
                .font(.caption)
                .foregroundStyle(.red)
            Spacer()
            Button("去设置", action: fix)
                .controlSize(.small)
        }
    }

    // MARK: - 检测逻辑

    private func refresh() {
        micOK = AVAudioApplication.shared.recordPermission == .granted
        remindersOK = EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
        axOK = AXIsProcessTrusted()
        stats = weeklyStats()
        hotkey = HotkeyOption.find(AppConfig.load().hotkeyKeyCode)
    }

    private func testAI() {
        aiState = .testing
        Task {
            let error = await TodoExtractor().testConnection(config: AppConfig.load())
            aiState = error.map { .fail($0) } ?? .ok
        }
    }

    private func openPrivacyPane(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }
}

/// 键帽视觉：模拟实体键盘上的修饰键
struct KeycapView: View {
    let symbol: String
    let label: String

    var body: some View {
        VStack(spacing: 2) {
            Text(symbol)
                .font(.system(size: 20, weight: .medium))
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(width: 86, height: 48)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor))
                .shadow(color: .black.opacity(0.25), radius: 0, y: 2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color.primary.opacity(0.15), lineWidth: 1)
        )
    }
}
