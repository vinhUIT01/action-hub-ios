import Foundation
import Security

/// APP_TOKEN storage in Keychain (never UserDefaults, never logged).
enum Keychain {
    private static let service = "app.actionhub.ios"
    private static let account = "app_token"

    @discardableResult
    static func save(_ token: String, insertOnly: Bool = false) -> Bool {
        let data = Data(token.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        if !insertOnly {
            let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
            guard status == errSecItemNotFound else { return status == errSecSuccess }
        }
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    static func read() -> ConfigStore.TokenState {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return .missing }
        guard status == errSecSuccess, let data = item as? Data,
              let value = String(data: data, encoding: .utf8), !value.isEmpty else { return .unavailable }
        return .present(value)
    }

    static func load() -> String? {
        guard case .present(let value) = read() else { return nil }
        return value
    }

    static var hasToken: Bool { load()?.isEmpty == false }
}
