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

    @Published var connected = false
    @Published var status = "Chưa kết nối"
    @Published var lastAlert = ""

    private var task: URLSessionWebSocketTask?
    private var session: URLSession!
    private var pingTimer: Timer?
    private var backoff: TimeInterval = 1
    private var started = false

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
    private var lastTs: Double {
        get { defaults.double(forKey: "last_ts") }
        set { defaults.set(newValue, forKey: "last_ts") }
    }
    private var seen: [String] {
        get { defaults.stringArray(forKey: "seen_ids") ?? [] }
        set { defaults.set(Array(newValue.suffix(200)), forKey: "seen_ids") }
    }

    override init() {
        ConfigStore.restoreIfNeeded()
        super.init()
        session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
    }

    func start() {
        guard !started else { return }
        started = true
        connect()
    }

    func restart() {
        ConfigStore.backup(hubURL: hubURL, deviceName: deviceName, token: Keychain.load())
        task?.cancel(with: .goingAway, reason: nil)
        backoff = 1
        connect()
    }

    private func connect() {
        let base = hubURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty, let rawToken = Keychain.load(), !rawToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              var comps = URLComponents(string: base) else {
            setStatus("Thiếu hub URL hoặc APP_TOKEN")
            return
        }
        comps.scheme = (comps.scheme == "http") ? "ws" : "wss"
        comps.path = "/ws"
        guard let url = comps.url else { setStatus("Hub URL không hợp lệ"); return }
        var req = URLRequest(url: url)
        req.setValue("Bearer \(rawToken.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization")
        let t = session.webSocketTask(with: req)
        task = t
        t.resume()
        receiveLoop(t)
        sendJSON(["type": "hello", "device": deviceName, "deviceId": deviceId, "since": lastTs])
        startPing(t)
    }

    private func startPing(_ t: URLSessionWebSocketTask) {
        pingTimer?.invalidate()
        pingTimer = Timer.scheduledTimer(withTimeInterval: 50, repeats: true) { [weak self] _ in
            t.send(.string("__ping")) { err in
                if err != nil { self?.scheduleReconnect() }
            }
        }
    }

    private func receiveLoop(_ t: URLSessionWebSocketTask) {
        t.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let e):
                DispatchQueue.main.async { self.status = "Lỗi: \(e.localizedDescription)" }
                self.scheduleReconnect()
            case .success(let msg):
                if case .string(let text) = msg { self.handle(text) }
                if self.task === t { self.receiveLoop(t) }
            }
        }
    }

    private func handle(_ text: String) {
        if text == "__pong" { return }
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = obj["type"] as? String else { return }
        switch type {
        case "hello-ok":
            backoff = 1
            DispatchQueue.main.async { self.connected = true; self.status = "Đã kết nối hub" }
        case "alert":
            handleAlert(obj)
        default:
            break
        }
    }

    private func handleAlert(_ obj: [String: Any]) {
        guard let id = obj["id"] as? String else { return }
        let kind = obj["kind"] as? String ?? "info"
        let message = obj["message"] as? String ?? ""
        let ts = (obj["ts"] as? NSNumber)?.doubleValue ?? 0
        if ts > lastTs { lastTs = ts }
        let duplicate = seen.contains(id)
        if !duplicate {
            seen.append(id)
            Notify.post(kind: kind, message: message, id: id)
            DispatchQueue.main.async { self.lastAlert = "[\(kind)] \(message)" }
        }
        sendJSON(["type": "ack", "id": id, "device": deviceName,
                  "shownAt": Date().timeIntervalSince1970 * 1000,
                  "duplicate": duplicate])
    }

    private func sendJSON(_ obj: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: obj),
              let text = String(data: data, encoding: .utf8) else { return }
        task?.send(.string(text)) { _ in }
    }

    private func scheduleReconnect() {
        DispatchQueue.main.async { self.connected = false; if !self.status.hasPrefix("Lỗi") { self.status = "Mất kết nối, đang nối lại…" } }
        pingTimer?.invalidate()
        let delay = backoff + Double.random(in: 0...1)
        backoff = min(backoff * 2, 60)
        DispatchQueue.global().asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.connect()
        }
    }

    private func setStatus(_ s: String) {
        DispatchQueue.main.async { self.status = s; self.connected = false }
    }
}

extension HubClient: URLSessionWebSocketDelegate {
    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask,
                    didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        scheduleReconnect()
    }
}
