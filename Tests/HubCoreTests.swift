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
        let new = try XCTUnwrap(inbox.receive(["id": "a", "ts": 1000.0, "body": "One"]))
        XCTAssertEqual(new.message, "One")
        XCTAssertEqual(new.date.timeIntervalSince1970, 1)
        XCTAssertEqual(inbox.receive(["id": "b", "ts": 999.0, "message": "Two"])?.message, "Two")
        _ = inbox.receive(["id": "c", "ts": 1000.0])
        inbox.markRead("a")
        inbox = Inbox(defaults: defaults)
        XCTAssertEqual(inbox.rows.map(\.id), ["a", "c", "b"])
        XCTAssertNil(inbox.receive(["id": "a", "ts": 1001.0]))
        XCTAssertEqual(inbox.unread, 2)
        inbox.markRead()
        XCTAssertEqual(Inbox(defaults: defaults).unread, 0)
        inbox.insert(HubAlert(id: "local", kind: "test", message: "Test", date: Date()))
        XCTAssertEqual(inbox.since, 1001)
        XCTAssertEqual(inbox.lastAlert, new.date)
    }

    func testBoundedHistoryAndLocalMidnight() {
        var inbox = Inbox(defaults: defaults)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 7 * 3600)!
        for index in 0...200 {
            inbox.insert(HubAlert(id: String(index), kind: "info", message: "",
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
        defaults.set(5678.0, forKey: "last_ts")
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.json").path
        let fixture = UUID().uuidString
        ConfigStore.backup(hubURL: "backup", deviceName: "tablet", token: fixture, destination: file)
        ConfigStore.backup(hubURL: "", deviceName: "", token: nil, destination: file)
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: file)[.posixPermissions] as? Int, 0o600)
        ConfigStore.restoreIfNeeded(destination: file, defaults: defaults, hasToken: true) { _ in XCTFail() }
        var inbox = Inbox(defaults: defaults)
        XCTAssertNil(inbox.receive(["id": "legacy", "ts": 1.0]))
        XCTAssertEqual(inbox.since, 5678)
        XCTAssertEqual(defaults.string(forKey: "hub_url"), "saved")
        XCTAssertEqual(defaults.string(forKey: "device_name"), "phone")
        XCTAssertEqual(defaults.string(forKey: "level_test"), "off")
        XCTAssertEqual(defaults.string(forKey: "device_id"), "device")
        defaults.removePersistentDomain(forName: suite)
        var restored: String?
        ConfigStore.restoreIfNeeded(destination: file, defaults: defaults, hasToken: false) { restored = $0 }
        XCTAssertEqual(restored, fixture)
        XCTAssertEqual(defaults.string(forKey: "hub_url"), "backup")
        XCTAssertEqual(defaults.string(forKey: "device_name"), "tablet")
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
        state.sent(id: "old", uptime: 4)
        XCTAssertEqual(state.wait(jitter: 0), 1)
        state.reply(id: "old", ok: true, uptime: 5)
        XCTAssertEqual(state.ackMilliseconds, 25)
    }
}
