import Foundation
import Security
import ToqueKit

/// What the phone keeps after a successful pairing (only once `prove` has passed).
public struct StoredPairing: Codable, Equatable, Sendable {
    public var config: ToqueConfig
    public var robotName: String
    public var phoneName: String

    public init(config: ToqueConfig, robotName: String, phoneName: String) {
        self.config = config
        self.robotName = robotName
        self.phoneName = phoneName
    }
}

public enum KeychainError: Error, Equatable {
    case status(OSStatus)
}

/// One generic-password item holding the pairing as JSON. Readable after the first unlock so that the
/// Live Activity's Pause button works with the phone locked.
public enum PairingStore {
    private static let service = "app.toque.companion"
    private static let account = "pairing"

    public static func load() -> StoredPairing? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else {
            return nil
        }
        return try? JSONDecoder().decode(StoredPairing.self, from: data)
    }

    public static func save(_ pairing: StoredPairing) throws {
        let data = try JSONEncoder().encode(pairing)
        // Update first: the stored pairing is only replaced once the new one is written, never deleted before.
        var status = SecItemUpdate(baseQuery as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var query = baseQuery
            query[kSecValueData as String] = data
            query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            status = SecItemAdd(query as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError.status(status) }
    }

    public static func delete() {
        SecItemDelete(baseQuery as CFDictionary)
    }

    private static var baseQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }
}
