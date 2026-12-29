import Foundation

struct HubAlert: Identifiable, Codable, Equatable {
    let id: String
    let kind: String
    let date: Date
    var isRead = false

    var title: String {
        switch kind {
        case "approval": return "Cần bạn phê duyệt"
        case "manual": return "Cần bạn thao tác"
        case "decision": return "Cần bạn lựa chọn"
        case "test": return "Thông báo thử"
        default: return "Thông tin từ Hub"
        }
    }

    // Notification bodies go directly to the system notification, never to the inbox.
    static func notificationBody(_ frame: [String: Any]) -> String {
        frame["body"] as? String ?? frame["message"] as? String ?? ""
    }

    static func milliseconds(_ value: Any?, received: Date) -> Double? {
        guard let number = value as? NSNumber else { return nil }
        let ts = number.doubleValue
        guard ts.rounded() == ts, ts >= 946684800000,
              ts <= received.timeIntervalSince1970 * 1000 + 300000 else { return nil }
        return ts
    }
}

struct Inbox {
    static let capacity = 200
    private static let key = "inbox_v1"
    private let defaults: UserDefaults
    private(set) var rows: [HubAlert]
    var unread: Int { rows.filter { !$0.isRead }.count }
    var since: Double {
        HubAlert.milliseconds(defaults.object(forKey: "last_ts"), received: Date()) ?? 0
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        rows = defaults.data(forKey: Self.key).flatMap {
            try? JSONDecoder().decode([HubAlert].self, from: $0)
        } ?? []
        if defaults.data(forKey: Self.key) != nil { persist() } // Strip old message fields.
        if defaults.object(forKey: "last_remote_alert") == nil, since > 0 {
            defaults.set(Date(timeIntervalSince1970: since / 1000), forKey: "last_remote_alert")
        }
    }

    func days(calendar: Calendar = .current) -> [Date] {
        Set(rows.map { calendar.startOfDay(for: $0.date) }).sorted(by: >)
    }

    // Keep exact server milliseconds for replay, independent of local tests and receipt times.
    mutating func receive(_ frame: [String: Any], received: Date = Date()) -> HubAlert? {
        guard let id = frame["id"] as? String, !id.isEmpty else { return nil }
        let ts = HubAlert.milliseconds(frame["ts"], received: received)
        let raw = frame["kind"] as? String ?? "info"
        let kind = ["approval", "manual", "decision", "info", "test"].contains(raw) ? raw : "info"
        let alert = HubAlert(id: id, kind: kind, date: ts.map { Date(timeIntervalSince1970: $0 / 1000) } ?? received)
        if let ts, ts > since { defaults.set(ts, forKey: "last_ts") }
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
