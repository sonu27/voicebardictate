import Foundation
import Security

protocol KeychainAccess {
    func contains(account: String) -> Bool
    func read(account: String) throws -> String?
    func save(_ value: String, account: String) throws
    func delete(account: String) throws
}

struct KeychainService: KeychainAccess {
    /// Keep the original service and bundle identifier across app renames.
    static let defaultService = "dev.arai.VoiceBarDictate"
    /// Placeholder service name used by earlier builds; items are migrated from it on first read.
    static let legacyService = "com.codex.voicebardictate"

    private let service: String

    init(service: String = KeychainService.defaultService) {
        self.service = service
    }

    private func query(for account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    // The menu needs only an existence check. Never request password data for a status badge.
    func contains(account: String) -> Bool {
        SecItemCopyMatching(query(for: account) as CFDictionary, nil) != errSecItemNotFound
    }

    func save(_ value: String, account: String) throws {
        let data = Data(value.utf8)
        let baseQuery = query(for: account)
        // Keep the item's access controls and the previous key if an update fails.
        let update = [kSecValueData as String: data]
        let status = SecItemUpdate(baseQuery as CFDictionary, update as CFDictionary)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound else { throw KeychainError.saveFailed(status) }

        var addQuery = baseQuery
        addQuery[kSecValueData as String] = data
        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            throw KeychainError.saveFailed(addStatus)
        }
    }

    func read(account: String) throws -> String? {
        var query = query(for: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeychainError.readFailed(status) }

        guard
            let data = item as? Data,
            let value = String(data: data, encoding: .utf8)
        else {
            throw KeychainError.readFailed(errSecDecode)
        }

        return value
    }

    func delete(account: String) throws {
        let status = SecItemDelete(query(for: account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.deleteFailed(status)
        }
    }
}

enum KeychainError: LocalizedError {
    case readFailed(OSStatus)
    case saveFailed(OSStatus)
    case deleteFailed(OSStatus)

    var errorDescription: String? {
        switch self {
        case .readFailed(let status):
            return "Couldn’t read the saved API key. Allow Keychain access and try again (OSStatus \(status))."
        case .saveFailed(let status):
            return "Could not save API key to Keychain (OSStatus \(status))."
        case .deleteFailed(let status):
            return "Could not remove API key from Keychain (OSStatus \(status))."
        }
    }
}
