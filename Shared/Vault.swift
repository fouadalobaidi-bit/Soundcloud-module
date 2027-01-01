import Foundation
import Security

/// What the app and the widget know together: the places, the source and the last weather.
///
/// It is kept in the keychain, in a group that both declare. The tool that signs the app swaps the part before the first dot
/// for its own team. If it gives the two no common group, each keeps its own copy, and the widget finds its place by itself.
enum Vault {
    private static let service = "com.fezo.sama.store", suffix = ".com.fezo.sama.shared"

    struct State: Codable {
        var here: Place?
        var saved: [Place] = []
        var source: Source = .google
        var weather: [String: Weather] = [:]
    }

    /// The group that this install can use, and whether the other half can read it too.
    static let group: (name: String?, isShared: Bool) = {
        let probe = "probe"
        SecItemDelete(query(probe, nil) as CFDictionary)
        var result: CFTypeRef?
        let add = query(probe, nil).merging([kSecValueData as String: Data([1]), kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock, kSecReturnAttributes as String: true]) { $1 }
        guard SecItemAdd(add as CFDictionary, &result) == errSecSuccess, let own = (result as? [String: Any])?[kSecAttrAccessGroup as String] as? String else { return (nil, false) }
        SecItemDelete(query(probe, own) as CFDictionary)
        if own.hasSuffix(suffix) { return (own, true) }
        guard let dot = own.firstIndex(of: ".") else { return (own, false) }
        let common = String(own[..<dot]) + suffix
        let test = query(probe, common).merging([kSecValueData as String: Data([1]), kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock]) { $1 }
        guard SecItemAdd(test as CFDictionary, nil) == errSecSuccess else { return (own, false) }
        SecItemDelete(query(probe, common) as CFDictionary)
        return (common, true)
    }()

    private static func query(_ account: String, _ group: String?) -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
        if let group { q[kSecAttrAccessGroup as String] = group }
        return q
    }

    static func read() -> State? {
        guard let name = group.name else { return nil }
        var result: CFTypeRef?
        let q = query("state", name).merging([kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]) { $1 }
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess, let packed = result as? Data, let data = try? (packed as NSData).decompressed(using: .zlib) as Data else { return nil }
        return try? JSONDecoder().decode(State.self, from: data)
    }

    static func write(_ state: State) {
        guard let name = group.name, let data = try? JSONEncoder().encode(state), let packed = try? (data as NSData).compressed(using: .zlib) as Data else { return }
        let q = query("state", name) as CFDictionary
        if SecItemUpdate(q, [kSecValueData as String: packed] as CFDictionary) == errSecItemNotFound {
            SecItemAdd(query("state", name).merging([kSecValueData as String: packed, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock]) { $1 } as CFDictionary, nil)
        }
    }
}
