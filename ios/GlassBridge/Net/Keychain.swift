import Foundation
import Security

struct PairedHost: Codable, Equatable, Sendable {
    let deviceId: String
    let token: String
    let fingerprint: String
    var addresses: [String]
    var computerName: String?
}

enum KeychainError: Error {
    case failed(OSStatus)
}

/// Stores the single paired computer as one generic-password item.
enum HostStore {
    private static let service = "dev.glassbridge.host"
    private static let account = "paired-host"

    static func load() throws -> PairedHost? {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else {
            throw KeychainError.failed(status)
        }
        return try JSONDecoder().decode(PairedHost.self, from: data)
    }

    static func save(_ host: PairedHost) throws {
        let data = try JSONEncoder().encode(host)
        let update: [String: Any] = [kSecValueData as String: data]
        let updateStatus = SecItemUpdate(baseQuery() as CFDictionary, update as CFDictionary)
        if updateStatus == errSecItemNotFound {
            var add = baseQuery()
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            try check(SecItemAdd(add as CFDictionary, nil))
        } else {
            try check(updateStatus)
        }
    }

    static func delete() throws {
        let status = SecItemDelete(baseQuery() as CFDictionary)
        if status != errSecItemNotFound {
            try check(status)
        }
    }

    private static func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    private static func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else { throw KeychainError.failed(status) }
    }
}
