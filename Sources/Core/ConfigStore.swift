import Foundation

/// Config backup OUTSIDE the app container so TrollStore reinstall/upgrade
/// (even uninstall + install) never loses hub URL / device name / token.
/// App is unsandboxed (TrollStore entitlements), file is 0600.
enum ConfigStore {
    static let dir = "/var/mobile/Library/ActionHub"
    static var path: String { dir + "/config.json" }

    static func socketURL(_ base: String) -> URL? {
        guard var parts = URLComponents(string: base),
              parts.scheme?.lowercased() == "https", parts.host?.isEmpty == false,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              (1...65535).contains(parts.port ?? 443) else { return nil }
        parts.scheme = "wss"
        parts.path = "/ws"
        return parts.url
    }

    @discardableResult
    static func backup(hubURL: String, deviceName: String, token: String?, destination: String = path) -> Bool {
        guard socketURL(hubURL) != nil, let token, !token.isEmpty else { return false }
        let obj = ["hubURL": hubURL, "deviceName": deviceName, "token": token]
        let folder = URL(fileURLWithPath: destination).deletingLastPathComponent()
        let temporary = folder.appendingPathComponent(UUID().uuidString)
        let manager = FileManager.default
        do {
            let data = try JSONSerialization.data(withJSONObject: obj)
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            // Stage privately in the same directory. Never truncate an existing backup on failure.
            guard manager.createFile(atPath: temporary.path, contents: nil,
                                     attributes: [.posixPermissions: 0o600]) else { return false }
            defer { try? manager.removeItem(at: temporary) }
            let file = try FileHandle(forWritingTo: temporary)
            try file.write(contentsOf: data)
            try file.synchronize()
            try file.close()
            return rename(temporary.path, destination) == 0
        } catch {
            return false
        }
    }

    static func restoreIfNeeded(destination: String = path, defaults d: UserDefaults = .standard,
                                hasToken: Bool, save: (String) -> Void) {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: destination)),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: String]
        else { return }
        if (d.string(forKey: "hub_url") ?? "").isEmpty, let v = obj["hubURL"] {
            d.set(v, forKey: "hub_url")
        }
        if (d.string(forKey: "device_name") ?? "").isEmpty, let v = obj["deviceName"] {
            d.set(v, forKey: "device_name")
        }
        if !hasToken, let t = obj["token"], !t.isEmpty {
            save(t)
        }
    }
}
