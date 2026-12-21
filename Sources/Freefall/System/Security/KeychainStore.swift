import Foundation
import Security

/// API keys for the HTTP model backends, stored as generic passwords in the login keychain.
///
/// Service "app.freefall.mac", one account per provider (e.g. "minimax", "anthropic", "custom").
/// Items are readable after the first unlock and never synced to iCloud. Values are never logged.
///
/// Reads hit the keychain (a few milliseconds, and on an unsigned or re-signed build macOS may ask the
/// user for permission), so read once and cache the key in memory rather than reading on every turn.
enum KeychainStore {
    static let service = "app.freefall.mac"
    /// Keychain access group tied to the development team, so keychain items survive
    /// re-signing (each codesign --sign creates a new code signature hash, but the
    /// access group stays the same across builds).
    ///
    /// A build signed by a different team (or ad hoc, as in a downloaded release)
    /// does not hold this entitlement, and macOS answers errSecMissingEntitlement.
    /// Every operation therefore falls back to the default access group, so API
    /// keys still save and load for anyone who downloads Control.
    static let accessGroup = "U9KQ4674J4.com.aryan.freefall"

    /// The outcome of reading an item: its value, no item, or a failure (the user denied access, the
    /// keychain is locked, authentication failed…) that says nothing about whether an item exists.
    enum ReadResult: Equatable {
        case found(String)
        case notFound
        case failed(OSStatus)
    }

    /// Reads the item, telling "there is none" apart from "it couldn't be read".
    static func readValue(account: String) -> ReadResult {
        var query = baseQuery(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        var status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecMissingEntitlement {
            query.removeValue(forKey: kSecAttrAccessGroup as String)
            status = SecItemCopyMatching(query as CFDictionary, &result)
        }
        switch status {
        case errSecSuccess:
            guard let data = result as? Data, let value = String(data: data, encoding: .utf8) else {
                return .failed(errSecDecode)
            }
            return .found(value)
        case errSecItemNotFound:
            return .notFound
        default:
            return .failed(status)
        }
    }

    /// The stored value, or nil if there is none (or it can't be read).
    static func read(account: String) -> String? {
        if case let .found(value) = readValue(account: account) { return value }
        return nil
    }

    /// Whether an item exists, without reading its value: an attributes-only query never asks the user
    /// for Keychain access, so it is safe at launch for every provider.
    static func exists(account: String) -> Bool {
        var query = baseQuery(account: account)
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        var status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecMissingEntitlement {
            query.removeValue(forKey: kSecAttrAccessGroup as String)
            status = SecItemCopyMatching(query as CFDictionary, &result)
        }
        return status == errSecSuccess
    }

    /// Stores `value` (replacing any previous one). An empty value deletes the item.
    @discardableResult
    static func save(_ value: String, account: String) -> Bool {
        guard !value.isEmpty else { return delete(account: account) }
        var query = baseQuery(account: account)
        let attributes: [String: Any] = [
            kSecValueData as String: Data(value.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]
        var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecMissingEntitlement {
            query.removeValue(forKey: kSecAttrAccessGroup as String)
            status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        }
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        let item = query.merging(attributes) { _, new in new }
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    /// Removes the item. Returns true if it is gone (including when there was none).
    @discardableResult
    static func delete(account: String) -> Bool {
        var query = baseQuery(account: account)
        var status = SecItemDelete(query as CFDictionary)
        if status == errSecMissingEntitlement || status == errSecItemNotFound {
            query.removeValue(forKey: kSecAttrAccessGroup as String)
            let fallback = SecItemDelete(query as CFDictionary)
            if status == errSecMissingEntitlement { status = fallback }
        }
        return status == errSecSuccess || status == errSecItemNotFound
    }

    private static func baseQuery(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessGroup as String: accessGroup,
            // Local only: never an iCloud Keychain item.
            kSecAttrSynchronizable as String: false,
        ]
    }
}
