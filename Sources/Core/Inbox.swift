import Foundation

struct HubAlert: Identifiable, Codable, Equatable {
    let id: String
    let kind: String
    let message: String
    let date: Date
    var isRead = false

    init(id: String, kind: String, message: String, date: Date) {
        self.id = id
        self.kind = kind
        self.message = message
        self.date = date
    }

    init?(frame: [String: Any], received: Date = Date()) {
        guard let id = frame["id"] as? String, !id.isEmpty else { return nil }
        let ts = frame["ts"] as? Double ?? 0
        self.init(id: id, kind: frame["kind"] as? String ?? "info",
                  message: frame["body"] as? String ?? frame["message"] as? String ?? "",
                  date: ts > 0 ? Date(timeIntervalSince1970: ts / 1000) : received)
    }
}

struct Inbox {
    static let capacity = 200
    private static let key = "inbox_v1"
    private let defaults: UserDefaults
    private(set) var rows: [HubAlert]
    var unread: Int { rows.filter { !$0.isRead }.count }
    var since: Double { defaults.double(forKey: "last_ts") }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        rows = defaults.data(forKey: Self.key).flatMap {
            try? JSONDecoder().decode([HubAlert].self, from: $0)
        } ?? []
    }

    func days(calendar: Calendar = .current) -> [Date] {
        Set(rows.map { calendar.startOfDay(for: $0.date) }).sorted(by: >)
    }

    // Keep exact server milliseconds for replay, independent of local tests and receipt times.
    mutating func receive(_ frame: [String: Any]) -> HubAlert? {
        guard let alert = HubAlert(frame: frame) else { return nil }
        if let ts = frame["ts"] as? Double, ts > since { defaults.set(ts, forKey: "last_ts") }
        var seen = defaults.stringArray(forKey: "seen_ids") ?? []
        guard !seen.contains(alert.id), !rows.contains(where: { $0.id == alert.id }) else { return nil }
        insert(alert)
        seen.append(alert.id)
        defaults.set(Array(seen.suffix(Self.capacity)), forKey: "seen_ids")
        defaults.set(max(alert.date, lastAlert ?? alert.date), forKey: "last_remote_alert")
        return alert
    }

    var lastAlert: Date? { defaults.object(forKey: "last_remote_alert") as? Date }

    mutating func insert(_ alert: HubAlert) {
        // Match Android when several server events share a millisecond.
        let index = rows.firstIndex { $0.date < alert.date || ($0.date == alert.date && $0.id > alert.id) } ?? rows.endIndex
        rows.insert(alert, at: index)
        if rows.count > Self.capacity { rows.removeLast() }
        persist()
    }

    mutating func markRead(_ id: String? = nil) {
        for index in rows.indices where id == nil || rows[index].id == id {
            rows[index].isRead = true
        }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(rows) { defaults.set(data, forKey: Self.key) }
    }
}
