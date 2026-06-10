import EventKit
import Foundation

enum RemindersError: LocalizedError {
    case accessDenied

    var errorDescription: String? {
        switch self {
        case .accessDenied: return "没有「提醒事项」访问权限，请在系统设置 > 隐私与安全性中开启"
        }
    }
}

/// 把解析出的待办写入系统提醒事项（EventKit）
final class RemindersWriter {
    private let store = EKEventStore()

    func requestAccess() async throws -> Bool {
        try await store.requestFullAccessToReminders()
    }

    /// 写入待办，返回 calendarItemIdentifier 列表（供撤销用）
    func add(_ todos: [TodoItem], listName: String?) throws -> [String] {
        let calendar = resolveCalendar(named: listName)
        var identifiers: [String] = []

        for todo in todos {
            let reminder = EKReminder(eventStore: store)
            reminder.calendar = calendar
            reminder.title = todo.title
            reminder.notes = todo.notes
            reminder.priority = Self.ekPriority(from: todo.priority)

            if let dueString = todo.due, let date = Self.parseDue(dueString) {
                reminder.dueDateComponents = Calendar.current.dateComponents(
                    [.year, .month, .day, .hour, .minute], from: date
                )
                // 有截止时间就同时挂一个提醒闹钟
                reminder.addAlarm(EKAlarm(absoluteDate: date))
            }

            try store.save(reminder, commit: false)
            identifiers.append(reminder.calendarItemIdentifier)
        }
        try store.commit()
        return identifiers
    }

    /// 按 identifier 删除提醒（撤销操作）
    func remove(identifiers: [String]) {
        for id in identifiers {
            if let item = store.calendarItem(withIdentifier: id) as? EKReminder {
                try? store.remove(item, commit: false)
            }
        }
        try? store.commit()
    }

    /// 查询一批提醒的存在/完成状态（用于周统计；已被删除的不计入）
    func completionStatus(for ids: [String]) -> (existing: Int, completed: Int) {
        var existing = 0
        var completed = 0
        for id in ids {
            if let reminder = store.calendarItem(withIdentifier: id) as? EKReminder {
                existing += 1
                if reminder.isCompleted { completed += 1 }
            }
        }
        return (existing, completed)
    }

    private func resolveCalendar(named name: String?) -> EKCalendar? {
        if let name, !name.isEmpty {
            let match = store.calendars(for: .reminder).first { $0.title == name }
            if let match { return match }
        }
        return store.defaultCalendarForNewReminders()
    }

    /// EKReminder 优先级约定：1 = 高，5 = 中，9 = 低，0 = 无
    private static func ekPriority(from priority: String?) -> Int {
        switch priority {
        case "high": return 1
        case "medium": return 5
        case "low": return 9
        default: return 0
        }
    }

    private static func parseDue(_ string: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
        return formatter.date(from: string)
    }
}
