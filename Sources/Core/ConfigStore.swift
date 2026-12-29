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

    enum TokenState {
        case present(String)
        case missing
        case unavailable
    }

    static func restoreIfNeeded(destination: String = path, defaults d: UserDefaults = .standard,
                                tokenState: TokenState, insert: (String) -> Bool) {
        let currentURL = d.string(forKey: "hub_url") ?? ""
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: destination)),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: String],
              let base = obj["hubURL"], let endpoint = socketURL(base),
              let backupToken = obj["token"], !backupToken.isEmpty,
              currentURL.isEmpty || socketURL(currentURL) == endpoint else { return }

        // A failed backup can leave a stale pair on disk. Validate every surviving
        // half before filling gaps, and never treat a locked Keychain as empty.
        switch tokenState {
        case .unavailable: return
        case .present(let token):
            guard token == backupToken else { return }
        case .missing:
            guard insert(backupToken) else { return }
        }
        if currentURL.isEmpty { d.set(base, forKey: "hub_url") }
        if (d.string(forKey: "device_name") ?? "").isEmpty, let name = obj["deviceName"] {
            d.set(name, forKey: "device_name")
        }
    }
}
