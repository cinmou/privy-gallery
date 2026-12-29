import Foundation
import Security

// In-memory Keychain shadowing Security.SecItem* so regression scripts exercise real
// Keychain-backed code without touching the host login keychain or requiring entitlements.
final class InMemoryKeychain {
    static let shared = InMemoryKeychain()
    private let lock = NSLock()
    private var store: [String: (data: Data, accessible: String?)] = [:]

    private func compositeKey(service: String, account: String) -> String {
        "\(service)::\(account)"
    }

    func reset() {
        lock.lock()
        defer { lock.unlock() }
        store.removeAll()
    }

    func add(_ query: CFDictionary) -> OSStatus {
        guard let dict = query as? [String: Any],
              let service = dict[kSecAttrService as String] as? String,
              let account = dict[kSecAttrAccount as String] as? String,
              let value = dict[kSecValueData as String] as? Data else {
            return errSecParam
        }
        lock.lock()
        defer { lock.unlock() }
        let key = compositeKey(service: service, account: account)
        if store[key] != nil { return errSecDuplicateItem }
        store[key] = (value, dict[kSecAttrAccessible as String] as? String)
        return errSecSuccess
    }

    func update(_ query: CFDictionary, _ attributes: CFDictionary) -> OSStatus {
        guard let dict = query as? [String: Any],
              let service = dict[kSecAttrService as String] as? String,
              let account = dict[kSecAttrAccount as String] as? String,
              let updates = attributes as? [String: Any],
              let value = updates[kSecValueData as String] as? Data else {
            return errSecParam
        }
        lock.lock()
        defer { lock.unlock() }
        let key = compositeKey(service: service, account: account)
        guard let existing = store[key] else { return errSecItemNotFound }
        let accessible = (updates[kSecAttrAccessible as String] as? String) ?? existing.accessible
        store[key] = (value, accessible)
        return errSecSuccess
    }

    func copyMatching(_ query: CFDictionary, _ result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
        guard let dict = query as? [String: Any],
              let service = dict[kSecAttrService as String] as? String,
              let account = dict[kSecAttrAccount as String] as? String else {
            return errSecParam
        }
        lock.lock()
        defer { lock.unlock() }
        let key = compositeKey(service: service, account: account)
        guard let entry = store[key] else { return errSecItemNotFound }
        if (dict[kSecReturnData as String] as? Bool) == true {
            result?.pointee = entry.data as CFData
        }
        return errSecSuccess
    }

    func delete(_ query: CFDictionary) -> OSStatus {
        guard let dict = query as? [String: Any],
              let service = dict[kSecAttrService as String] as? String else {
            return errSecParam
        }
        lock.lock()
        defer { lock.unlock() }
        if let account = dict[kSecAttrAccount as String] as? String {
            let key = compositeKey(service: service, account: account)
            return store.removeValue(forKey: key) != nil ? errSecSuccess : errSecItemNotFound
        }
        let prefix = "\(service)::"
        let matchingKeys = store.keys.filter { $0.hasPrefix(prefix) }
        matchingKeys.forEach { store.removeValue(forKey: $0) }
        return matchingKeys.isEmpty ? errSecItemNotFound : errSecSuccess
    }

    func accessible(service: String, account: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return store[compositeKey(service: service, account: account)]?.accessible
    }

    func exists(service: String, account: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return store[compositeKey(service: service, account: account)] != nil
    }
}

func SecItemAdd(_ attributes: CFDictionary, _ result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
    InMemoryKeychain.shared.add(attributes)
}
func SecItemUpdate(_ query: CFDictionary, _ attributesToUpdate: CFDictionary) -> OSStatus {
    InMemoryKeychain.shared.update(query, attributesToUpdate)
}
func SecItemCopyMatching(_ query: CFDictionary, _ result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
    InMemoryKeychain.shared.copyMatching(query, result)
}
@discardableResult
func SecItemDelete(_ query: CFDictionary) -> OSStatus {
    InMemoryKeychain.shared.delete(query)
}
