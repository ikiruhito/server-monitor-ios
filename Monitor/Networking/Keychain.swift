import Foundation
import Security

// MARK: - Keychain
//
// token 只允许落在 Keychain（kSecClassGenericPassword，WhenUnlockedThisDeviceOnly）。
// 工程里没有任何 UserDefaults 写入 token 的代码路径；服务器地址（非机密）也放在 Keychain，
// 与 token 同域管理，避免两处状态不一致。

enum KeychainError: Error, LocalizedError {
    case unexpectedStatus(OSStatus)
    case dataConversion

    var errorDescription: String? {
        switch self {
        case .unexpectedStatus(let s): return "Keychain 操作失败（\(s)）"
        case .dataConversion: return "Keychain 数据转换失败"
        }
    }
}

struct Keychain {
    static let service = "fun.purefeed.monitor"

    enum Key: String {
        case token = "server_token"
        case baseURL = "server_base_url"
        case lastReadTs = "logs_last_read_ts"
    }

    static func set(_ value: String, for key: Key) throws {
        try setData(Data(value.utf8), for: key)
    }

    static func setData(_ data: Data, for key: Key) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue
        ]
        let attrs: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let status = SecItemUpdate(query as CFDictionary, attrs as CFDictionary)
        if status == errSecSuccess { return }
        if status == errSecItemNotFound {
            var add = query
            add.merge(attrs) { _, new in new }
            let addStatus = SecItemAdd(add as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw KeychainError.unexpectedStatus(addStatus) }
            return
        }
        throw KeychainError.unexpectedStatus(status)
    }

    static func string(for key: Key) throws -> String? {
        try readString(for: key)
    }

    static func readString(for key: Key) throws -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeychainError.unexpectedStatus(status) }
        guard let data = item as? Data else { throw KeychainError.dataConversion }
        guard let string = String(data: data, encoding: .utf8) else { throw KeychainError.dataConversion }
        return string
    }

    static func data(for key: Key) throws -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeychainError.unexpectedStatus(status) }
        guard let data = item as? Data else { throw KeychainError.dataConversion }
        return data
    }

    @discardableResult
    static func delete(_ key: Key) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    @discardableResult
    static func deleteAll() -> Bool {
        var allDeleted = true
        for key in [Key.token, .baseURL, .lastReadTs] {
            allDeleted = delete(key) && allDeleted
        }
        return allDeleted
    }
}
