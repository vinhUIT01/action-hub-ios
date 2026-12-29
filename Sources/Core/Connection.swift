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
    private struct Pending {
        let id: String
        var start: TimeInterval?
        var replies = 1
    }
    private var pending: [Pending] = []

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
        ackMilliseconds = nil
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
        guard !id.isEmpty, id.utf8.count <= 512 else { return }
        if let index = pending.firstIndex(where: { $0.id == id }) {
            // Two overlapping sends share an ID, so neither response has a reliable RTT.
            pending[index].start = nil
            pending[index].replies += 1
            return
        }
        if pending.count >= 128 { pending.removeFirst() }
        pending.append(Pending(id: id, start: uptime))
    }

    mutating func reply(id: String, ok: Bool, uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard let index = pending.firstIndex(where: { $0.id == id }) else { return }
        let start = pending[index].start
        pending[index].replies -= 1
        if pending[index].replies == 0 { pending.remove(at: index) }
        if ok, let start, uptime >= start { ackMilliseconds = Int(((uptime - start) * 1000).rounded()) }
    }
}
