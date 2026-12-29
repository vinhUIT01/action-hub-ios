import Foundation
import UIKit
import UserNotifications

/// WebSocket client for the Action Hub Cloudflare Worker.
/// Protocol (must match worker/worker.js):
///   connect wss://<hub>/ws with Authorization: Bearer <APP_TOKEN>
///   send {"type":"hello","device":...,"deviceId":...,"since":<lastTs>}
///   keepalive text frame "__ping" -> "__pong" (DO auto-response)
///   receive {"type":"alert","id":...,"kind":...,"message":...,"ts":...}
///   reply {"type":"ack","id":...,"device":...,"shownAt":<ms>}
final class HubClient: NSObject, ObservableObject {
    static let shared = HubClient()

    @Published private(set) var connection = Connection()
    @Published var inbox = Inbox()
    @Published private(set) var hint = ""

    private var task: URLSessionWebSocketTask?
    private var session: URLSession!
    private var pingTimer: Timer?
    private var retryTimer: Timer?
    private var deadline: Timer?
    private var started = false
    var allowsSettings: Bool { session != nil }

    private var defaults: UserDefaults { .standard }
    var hubURL: String {
        get { defaults.string(forKey: "hub_url") ?? "" }
        set { defaults.set(newValue, forKey: "hub_url") }
    }
    var deviceName: String {
        get { defaults.string(forKey: "device_name") ?? UIDevice.current.name }
        set { defaults.set(newValue, forKey: "device_name") }
    }
    private var deviceId: String {
        if let id = defaults.string(forKey: "device_id") { return id }
        let id = "ios-" + UUID().uuidString.prefix(8).lowercased()
        defaults.set(id, forKey: "device_id")
        return id
    }

    override init() {
        super.init()
        #if DEBUG && targetEnvironment(simulator)
        if let mode = ProcessInfo.processInfo.environment["HUB_PREVIEW"] {
            preview(mode)
            return
        }
        #endif
        ConfigStore.restoreIfNeeded(tokenState: Keychain.read()) { Keychain.save($0, insertOnly: true) }
        connection.lastConnected = defaults.object(forKey: "last_connected") as? Date
        session = URLSession(configuration: .default, delegate: self, delegateQueue: .main)
    }

    func start() {
        guard !started else { return }
        started = true
        connect()
    }

    func restart() -> Bool {
        let backedUp = ConfigStore.backup(hubURL: hubURL, deviceName: deviceName, token: Keychain.load())
        stop()
        connection = Connection(lastConnected: connection.lastConnected)
        connect()
        return backedUp
    }

    func test() {
        let alert = HubAlert(id: "local-" + UUID().uuidString, kind: "test", date: Date())
        inbox.insert(alert)
        Notify.post(kind: alert.kind, message: "Thông báo thử trên thiết bị này", id: alert.id)
    }

    private func connect(retry: Bool = false) {
        let base = hubURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty, let rawToken = Keychain.load(), !rawToken.isEmpty else {
            hint = "Mở cài đặt để nhập địa chỉ Hub và APP_TOKEN."
            return
        }
        guard let url = ConfigStore.socketURL(base) else {
            hint = "Kiểm tra địa chỉ HTTPS của Hub trong cài đặt."
            return
        }
        hint = ""
        connection.begin(retry: retry)
        var req = URLRequest(url: url)
        req.setValue("Bearer \(rawToken.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization")
        let t = session.webSocketTask(with: req)
        task = t
        t.resume()
        receiveLoop(t)
        sendJSON(["type": "hello", "device": deviceName, "deviceId": deviceId, "since": inbox.since], on: t)
        expectResponse(t)
    }

    private func expectResponse(_ t: URLSessionWebSocketTask) {
        deadline?.invalidate()
        deadline = Timer.scheduledTimer(withTimeInterval: 20, repeats: false) { [weak self] _ in
            self?.failed(t)
        }
    }

    private func startPing(_ t: URLSessionWebSocketTask) {
        pingTimer?.invalidate()
        pingTimer = Timer.scheduledTimer(withTimeInterval: 50, repeats: true) { [weak self] _ in
            guard let self, self.task === t else { return }
            self.expectResponse(t)
            self.send("__ping", on: t)
        }
    }

    private func receiveLoop(_ t: URLSessionWebSocketTask) {
        t.receive { [weak self] result in
            DispatchQueue.main.async {
                guard let self, self.task === t else { return }
                switch result {
                case .failure: self.failed(t)
                case .success(let msg):
                    if case .string(let text) = msg { self.handle(text, on: t) }
                    self.receiveLoop(t)
                }
            }
        }
    }

    private func handle(_ text: String, on t: URLSessionWebSocketTask) {
        if text == "__pong" {
            if connection.phase == .online { deadline?.invalidate() }
            return
        }
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = obj["type"] as? String else { return }
        switch type {
        case "hello-ok":
            deadline?.invalidate()
            connection.opened()
            defaults.set(connection.lastConnected, forKey: "last_connected")
            startPing(t)
        case "alert":
            guard let id = obj["id"] as? String, !id.isEmpty else { return }
            let alert = inbox.receive(obj)
            if let alert { Notify.post(kind: alert.kind, message: HubAlert.notificationBody(obj), id: id) }
            connection.sent(id: id)
            sendJSON(["type": "ack", "id": id, "device": deviceName,
                      "shownAt": Date().timeIntervalSince1970 * 1000,
                      "duplicate": alert == nil], on: t)
        case "ack-ok", "ack-error":
            if let id = obj["id"] as? String { connection.reply(id: id, ok: type == "ack-ok") }
        default: break
        }
    }

    private func sendJSON(_ obj: [String: Any], on t: URLSessionWebSocketTask) {
        guard let data = try? JSONSerialization.data(withJSONObject: obj),
              let text = String(data: data, encoding: .utf8) else { return }
        send(text, on: t)
    }

    private func send(_ text: String, on t: URLSessionWebSocketTask) {
        t.send(.string(text)) { [weak self] error in
            if error != nil { DispatchQueue.main.async { self?.failed(t) } }
        }
    }

    private func stop() {
        pingTimer?.invalidate()
        retryTimer?.invalidate()
        deadline?.invalidate()
        let old = task
        task = nil
        old?.cancel(with: .goingAway, reason: nil)
        connection.disconnect()
    }

    // All state transitions run on main. Only the active socket can queue one retry.
    private func failed(_ t: URLSessionWebSocketTask) {
        guard task === t else { return }
        stop()
        let delay = connection.wait()
        retryTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            self?.connect(retry: true)
        }
    }
}

extension HubClient: URLSessionWebSocketDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        // Never forward the authenticated handshake to another destination.
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask,
                    didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        failed(webSocketTask)
    }
}

#if DEBUG && targetEnvironment(simulator)
private extension HubClient {
    func preview(_ mode: String) {
        let name = "preview-" + UUID().uuidString
        inbox = Inbox(defaults: UserDefaults(suiteName: name)!)
        let now = Date()
        let samples: [(String, String, TimeInterval)] = [
            ("manual", "Kiểm tra kết quả trên thiết bị", 185),
            ("approval", "Duyệt bản cập nhật ứng dụng", 45),
            ("decision", "Chọn phiên bản để kiểm thử", 650),
            ("info", "Đã hoàn tất đồng bộ", 86400),
            ("test", "Thử thông báo", 88000)
        ]
        for (kind, message, age) in samples {
            _ = inbox.receive(["id": kind, "kind": kind, "body": message,
                               "ts": (now.addingTimeInterval(-age).timeIntervalSince1970 * 1000).rounded()])
        }
        inbox.markRead("info")
        inbox.markRead("test")
        connection.begin(retry: true)
        connection.opened(now: now.addingTimeInterval(-1200))
        connection.ackMilliseconds = 82
        if mode == "retry" { _ = connection.wait(now: now.addingTimeInterval(25), jitter: 0) }
    }
}
#endif
