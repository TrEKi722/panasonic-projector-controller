import Foundation
import Security

/// Stores the optional PJLink password.
enum Keychain {
    private static let item: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "ProjectorBar",
        kSecAttrAccount as String: "pjlink",
    ]

    static func password() -> String {
        var query = item
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    static func setPassword(_ password: String) {
        SecItemDelete(item as CFDictionary)
        guard !password.isEmpty else { return }
        var query = item
        query[kSecValueData as String] = Data(password.utf8)
        SecItemAdd(query as CFDictionary, nil)
    }
}
