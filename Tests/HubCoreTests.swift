import XCTest
@testable import HubCore

final class HubCoreTests: XCTestCase {
    let suite = UUID().uuidString
    lazy var defaults = UserDefaults(suiteName: suite)!

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    func testReplayAndReadState() throws {
        var inbox = Inbox(defaults: defaults)
        let new = try XCTUnwrap(inbox.receive(["id": "a", "ts": 1700000000000.0, "body": "One"]))
        XCTAssertEqual(HubAlert.notificationBody(["body": "One"]), "One")
        XCTAssertEqual(new.date.timeIntervalSince1970, 1700000000)
        XCTAssertEqual(HubAlert.notificationBody(["message": "Two"]), "Two")
        _ = inbox.receive(["id": "b", "ts": 1699999999999.0, "message": "Two"])
        let data = try XCTUnwrap(defaults.data(forKey: "inbox_v1"))
        let json = String(decoding: data, as: UTF8.self)
        for text in ["One", "Two", "body", "message"] {
            XCTAssertFalse(json.contains(text))
        }
        _ = inbox.receive(["id": "c", "ts": 1700000000000.0])
        inbox.markRead("a")
        inbox = Inbox(defaults: defaults)
        XCTAssertEqual(inbox.rows.map(\.id), ["a", "c", "b"])
        XCTAssertNil(inbox.receive(["id": "a", "ts": 1700000000001.0]))
        XCTAssertEqual(inbox.unread, 2)
        inbox.markRead()
        XCTAssertEqual(Inbox(defaults: defaults).unread, 0)
        inbox.insert(HubAlert(id: "local", kind: "test", date: Date()))
        XCTAssertEqual(inbox.since, 1700000000001)
        XCTAssertEqual(inbox.lastAlert, new.date)
    }

    func testBoundedHistoryAndLocalMidnight() {
        var inbox = Inbox(defaults: defaults)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 7 * 3600)!
        for index in 0...200 {
            inbox.insert(HubAlert(id: String(index), kind: "info",
                                  date: Date(timeIntervalSince1970: Double(17 * 3600 + index - 100))))
        }
        XCTAssertEqual(inbox.rows.count, 200)
        XCTAssertEqual(inbox.rows.last?.id, "1")
        XCTAssertEqual(inbox.days(calendar: calendar).map(\.timeIntervalSince1970), [61200, -25200])
    }

    func testUpgradeAndExternalRecovery() throws {
        defaults.set("saved", forKey: "hub_url")
        defaults.set("phone", forKey: "device_name")
        defaults.set("off", forKey: "level_test")
        defaults.set("device", forKey: "device_id")
        defaults.set(["legacy"], forKey: "seen_ids")
        defaults.set(1700000000000.0, forKey: "last_ts")
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.json").path
        let fixture = UUID().uuidString
        ConfigStore.backup(hubURL: "https://example.invalid", deviceName: "tablet", token: fixture, destination: file)
        let backup = try Data(contentsOf: URL(fileURLWithPath: file))
        XCTAssertFalse(ConfigStore.backup(hubURL: "https://example.invalid", deviceName: "", token: nil, destination: file))
        XCTAssertFalse(ConfigStore.backup(hubURL: "http://example.invalid", deviceName: "", token: fixture, destination: file))
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: file)), backup)
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: file)[.posixPermissions] as? Int, 0o600)
        ConfigStore.restoreIfNeeded(destination: file, defaults: defaults, tokenState: .present(fixture)) { _ in XCTFail(); return false }
        var inbox = Inbox(defaults: defaults)
        XCTAssertNil(inbox.receive(["id": "legacy", "ts": 1.0]))
        XCTAssertEqual(inbox.since, 1700000000000)
        XCTAssertEqual(inbox.lastAlert?.timeIntervalSince1970, 1700000000)
        XCTAssertEqual(defaults.string(forKey: "hub_url"), "saved")
        XCTAssertEqual(defaults.string(forKey: "device_name"), "phone")
        XCTAssertEqual(defaults.string(forKey: "level_test"), "off")
        XCTAssertEqual(defaults.string(forKey: "device_id"), "device")
        defaults.removePersistentDomain(forName: suite)
        var restored: String?
        ConfigStore.restoreIfNeeded(destination: file, defaults: defaults, tokenState: .missing) { restored = $0; return true }
        XCTAssertEqual(restored, fixture)
        XCTAssertEqual(defaults.string(forKey: "hub_url"), "https://example.invalid")
        XCTAssertEqual(defaults.string(forKey: "device_name"), "tablet")
    }

    func testPartialRestoreRequiresMatchingSurvivors() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.json").path
        let fixture = UUID().uuidString
        let base = "https://a.invalid"
        XCTAssertTrue(ConfigStore.backup(hubURL: base, deviceName: "old", token: fixture, destination: file))

        func noInsert(_ state: ConfigStore.TokenState) {
            ConfigStore.restoreIfNeeded(destination: file, defaults: defaults, tokenState: state) { _ in
                XCTFail("Unexpected Keychain write")
                return false
            }
        }

        noInsert(.present(UUID().uuidString))
        noInsert(.unavailable)
        ConfigStore.restoreIfNeeded(destination: file, defaults: defaults, tokenState: .missing) { _ in false }
        XCTAssertNil(defaults.string(forKey: "hub_url"))
        XCTAssertNil(defaults.string(forKey: "device_name"))

        for other in ["https://b.invalid", "https://a.invalid:8443", "http://a.invalid"] {
            defaults.set(other, forKey: "hub_url")
            noInsert(.missing)
            noInsert(.present(UUID().uuidString))
            XCTAssertEqual(defaults.string(forKey: "hub_url"), other)
            XCTAssertNil(defaults.string(forKey: "device_name"))
        }

        defaults.set(base + "/", forKey: "hub_url")
        noInsert(.unavailable)
        XCTAssertNil(defaults.string(forKey: "device_name"))
        var restored: String?
        ConfigStore.restoreIfNeeded(destination: file, defaults: defaults, tokenState: .missing) {
            restored = $0
            return true
        }
        XCTAssertEqual(restored, fixture)
        XCTAssertEqual(defaults.string(forKey: "hub_url"), base + "/")
        XCTAssertEqual(defaults.string(forKey: "device_name"), "old")

        defaults.removePersistentDomain(forName: suite)
        noInsert(.present(fixture))
        XCTAssertEqual(defaults.string(forKey: "hub_url"), base)
    }

    func testRetryAndMatchedACK() {
        var state = Connection()
        let now = Date()
        state.begin(retry: false)
        XCTAssertEqual(state.wait(now: now, jitter: 0), 1)
        XCTAssertEqual(state.retryAt, now.addingTimeInterval(1))
        state.begin(retry: true)
        XCTAssertEqual(state.retries, 1)
        XCTAssertNil(state.retryAt)
        XCTAssertEqual(state.wait(jitter: 0), 2)
        state.begin(retry: true)
        state.opened(now: now)
        XCTAssertEqual(state.lastConnected, now)
        state.sent(id: "a", uptime: 2)
        state.sent(id: "b", uptime: 3)
        state.reply(id: "c", ok: true, uptime: 4)
        state.reply(id: "a", ok: false, uptime: 4)
        XCTAssertNil(state.ackMilliseconds)
        state.reply(id: "b", ok: true, uptime: 3.025)
        XCTAssertEqual(state.ackMilliseconds, 25)
        state.sent(id: "ambiguous", uptime: 4)
        state.sent(id: "ambiguous", uptime: 4.1)
        state.reply(id: "ambiguous", ok: true, uptime: 4.2)
        state.reply(id: "ambiguous", ok: true, uptime: 4.3)
        state.reply(id: "b", ok: true, uptime: 4.4)
        XCTAssertEqual(state.ackMilliseconds, 25)
        state.sent(id: "ambiguous", uptime: 5)
        state.reply(id: "ambiguous", ok: true, uptime: 5.031)
        XCTAssertEqual(state.ackMilliseconds, 31)
        state.sent(id: "old", uptime: 6)
        XCTAssertEqual(state.wait(jitter: 0), 1)
        state.reply(id: "old", ok: true, uptime: 5)
        XCTAssertNil(state.ackMilliseconds)
    }

    func testTimestampValidation() {
        let received = Date(timeIntervalSince1970: 1700000000)
        var inbox = Inbox(defaults: defaults)
        let invalid: [Any] = [1700000000, 946684799999, 1700000300001, 1700000000000.5,
                              "1700000000000", Double.nan, Double.infinity, true, NSNull()]
        for (index, ts) in invalid.enumerated() {
            let alert = inbox.receive(["id": String(index), "ts": ts], received: received)
            XCTAssertEqual(alert?.date, received)
            XCTAssertEqual(inbox.since, 0)
        }
        for ts in [946684800000, 1700000300000] {
            _ = inbox.receive(["id": String(ts), "ts": ts], received: received)
            XCTAssertEqual(inbox.since, Double(ts))
        }
    }

    func testHTTPSOnly() {
        XCTAssertEqual(ConfigStore.socketURL("https://example.invalid:443/")?.absoluteString,
                       "wss://example.invalid:443/ws")
        for url in ["http://example.invalid", "ws://example.invalid", "wss://example.invalid",
                    "https://user@example.invalid", "https://user:x@example.invalid",
                    "https://example.invalid?", "https://example.invalid/#", "https://",
                    "example.invalid", "https://example.invalid:65536"] {
            XCTAssertNil(ConfigStore.socketURL(url))
        }
    }
}
