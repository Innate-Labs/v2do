import Foundation

/// 本地统计存储：记录 V2Do 创建过的提醒 ID + 时间，用于菜单栏周统计
final class StatsStore {
    struct Entry: Codable {
        let id: String
        let createdAt: Date
    }

    private static var fileURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/v2do/stats.json")
    }

    private var entries: [Entry] = []

    init() {
        if let data = try? Data(contentsOf: Self.fileURL),
           let loaded = try? JSONDecoder().decode([Entry].self, from: data) {
            entries = loaded
        }
        prune()
    }

    /// 记录一批新创建的提醒
    func record(ids: [String]) {
        let now = Date()
        entries.append(contentsOf: ids.map { Entry(id: $0, createdAt: now) })
        persist()
    }

    /// 撤销时移除记录（避免统计虚高）
    func remove(ids: [String]) {
        let removed = Set(ids)
        entries.removeAll { removed.contains($0.id) }
        persist()
    }

    /// 本周（自然周）创建的提醒 ID 列表
    func idsThisWeek() -> [String] {
        guard let weekStart = Calendar.current.dateInterval(of: .weekOfYear, for: Date())?.start else {
            return []
        }
        return entries.filter { $0.createdAt >= weekStart }.map(\.id)
    }

    /// 只保留最近 90 天，避免文件无限增长
    private func prune() {
        let cutoff = Calendar.current.date(byAdding: .day, value: -90, to: Date()) ?? .distantPast
        let before = entries.count
        entries.removeAll { $0.createdAt < cutoff }
        if entries.count != before { persist() }
    }

    private func persist() {
        try? FileManager.default.createDirectory(
            at: Self.fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if let data = try? JSONEncoder().encode(entries) {
            try? data.write(to: Self.fileURL)
        }
    }
}
