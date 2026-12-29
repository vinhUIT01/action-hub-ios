import Foundation

struct Connection {
    enum Phase: String {
        case offline = "Ngoại tuyến"
        case connecting = "Đang kết nối"
        case retrying = "Đang kết nối lại"
        case online = "Đã kết nối"
    }

    var phase: Phase = .offline
    var lastConnected: Date?
    var retries = 0
    var retryAt: Date?
    var ackMilliseconds: Int?
    private var backoff: TimeInterval = 1
    private var pending: [(id: String, start: TimeInterval)] = []

    init(lastConnected: Date? = nil) { self.lastConnected = lastConnected }

    mutating func begin(retry: Bool) {
        if retry { retries += 1 }
        phase = retry ? .retrying : .connecting
        retryAt = nil
    }

    mutating func opened(now: Date = Date()) {
        phase = .online
        lastConnected = now
        backoff = 1
    }

    mutating func disconnect() {
        phase = .offline
        pending.removeAll()
        retryAt = nil
    }

    mutating func wait(now: Date = Date(), jitter: Double = .random(in: 0...1)) -> TimeInterval {
        disconnect()
        let delay = backoff + jitter
        retryAt = now.addingTimeInterval(delay)
        backoff = min(backoff * 2, 60)
        return delay
    }

    mutating func sent(id: String, uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        if pending.count >= 200 { pending.removeFirst() }
        pending.append((id, uptime))
    }

    mutating func reply(id: String, ok: Bool, uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard let index = pending.firstIndex(where: { $0.id == id }) else { return }
        let start = pending.remove(at: index).start
        if ok { ackMilliseconds = Int(((uptime - start) * 1000).rounded()) }
    }
}
