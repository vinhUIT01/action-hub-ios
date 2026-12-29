import Foundation

/// Config backup OUTSIDE the app container so TrollStore reinstall/upgrade
/// (even uninstall + install) never loses hub URL / device name / token.
/// App is unsandboxed (TrollStore entitlements), file is 0600.
enum ConfigStore {
    static let dir = "/var/mobile/Library/ActionHub"
    static var path: String { dir + "/config.json" }

    static func backup(hubURL: String, deviceName: String, token: String?, destination: String = path) {
        var obj: [String: String] = ["hubURL": hubURL, "deviceName": deviceName]
        guard let token, !token.isEmpty else { return }
        obj["token"] = token
        guard let data = try? JSONSerialization.data(withJSONObject: obj) else { return }
        try? FileManager.default.createDirectory(atPath: (destination as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try? data.write(to: URL(fileURLWithPath: destination), options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination)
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
