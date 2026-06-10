import Foundation
import UserNotifications

/// 系统通知：成功创建后弹通知确认，附「撤销」按钮删掉刚建的提醒
final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    static let undoActionID = "V2DO_UNDO"
    static let categoryID = "V2DO_RESULT"

    /// 通知 ID → 这次创建的提醒 identifiers（撤销时用）
    private var undoMap: [String: [String]] = [:]
    private let remindersWriter: RemindersWriter
    /// 撤销发生时回调（用于同步清理统计等）
    private let onUndo: ([String]) -> Void

    /// 非 bundle 环境（swift run 调试）下 UNUserNotificationCenter 会崩，须跳过
    private var available: Bool { Bundle.main.bundleIdentifier != nil }

    init(remindersWriter: RemindersWriter, onUndo: @escaping ([String]) -> Void = { _ in }) {
        self.remindersWriter = remindersWriter
        self.onUndo = onUndo
        super.init()
    }

    func setup() {
        guard available else { return }
        let center = UNUserNotificationCenter.current()
        center.delegate = self

        let undo = UNNotificationAction(
            identifier: Self.undoActionID,
            title: "撤销",
            options: [.destructive]
        )
        let category = UNNotificationCategory(
            identifier: Self.categoryID,
            actions: [undo],
            intentIdentifiers: []
        )
        center.setNotificationCategories([category])
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// 成功通知（带撤销）
    func notifySuccess(todos: [TodoItem], reminderIDs: [String]) {
        guard available else {
            print("[v2do] 已创建 \(todos.count) 条待办：\(todos.map(\.title).joined(separator: " / "))")
            return
        }
        let content = UNMutableNotificationContent()
        content.title = todos.count == 1 ? "已创建待办" : "已创建 \(todos.count) 条待办"
        content.body = todos.map { todo in
            if let due = todo.due {
                return "\(todo.title)（\(Self.humanize(due))）"
            }
            return todo.title
        }.joined(separator: "\n")
        content.sound = .default
        content.categoryIdentifier = Self.categoryID

        let id = UUID().uuidString
        undoMap[id] = reminderIDs
        let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    /// 失败 / 提示通知
    func notify(title: String, body: String) {
        guard available else {
            print("[v2do] \(title): \(body)")
            return
        }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: UUID().uuidString, content: content, trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    // MARK: - UNUserNotificationCenterDelegate

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        defer { completionHandler() }
        guard response.actionIdentifier == Self.undoActionID else { return }
        let notificationID = response.notification.request.identifier
        if let ids = undoMap.removeValue(forKey: notificationID) {
            remindersWriter.remove(identifiers: ids)
            onUndo(ids)
            notify(title: "已撤销", body: "刚创建的 \(ids.count) 条待办已删除")
        }
    }

    /// app 在前台时也要展示通知
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    /// "2026-06-11T15:00" → "6月11日 15:00"
    private static func humanize(_ due: String) -> String {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd'T'HH:mm"
        guard let date = parser.date(from: due) else { return due }
        let out = DateFormatter()
        out.locale = Locale(identifier: "zh_CN")
        out.dateFormat = "M月d日 HH:mm"
        return out.string(from: date)
    }
}
