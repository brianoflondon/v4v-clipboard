import Foundation
import Security

struct KeychainError: Error {
    var status: OSStatus

    var message: String {
        if let text = SecCopyErrorMessageString(status, nil) as String?, !text.isEmpty {
            return text
        }
        return "Keychain error \(status)."
    }
}

final class KeychainPasswords {
    private let service = "com.bol.simpleclipboard.password"

    func save(account: String, secret: String, label: String) throws {
        let data = Data(secret.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let values: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrLabel as String: "Simple Clipboard: \(label)",
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlocked
        ]
        let existing = SecItemCopyMatching(query as CFDictionary, nil)
        if existing == errSecSuccess {
            let updated = SecItemUpdate(query as CFDictionary, values as CFDictionary)
            guard updated == errSecSuccess else { throw KeychainError(status: updated) }
            return
        }
        if existing != errSecItemNotFound {
            throw KeychainError(status: existing)
        }
        var add = query
        values.forEach { add[$0.key] = $0.value }
        let added = SecItemAdd(add as CFDictionary, nil)
        guard added == errSecSuccess else { throw KeychainError(status: added) }
    }

    func load(account: String) throws -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess else { throw KeychainError(status: status) }
        guard let data = item as? Data, let secret = String(data: data, encoding: .utf8) else {
            throw KeychainError(status: errSecDecode)
        }
        return secret
    }

    func delete(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}
