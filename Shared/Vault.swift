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
        // A name of its own: the app and the widget may look for the group at the same moment.
        let probe = "probe-" + UUID().uuidString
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

    static func read() -> State? { data("state").flatMap { try? JSONDecoder().decode(State.self, from: $0) } }
    static func write(_ state: State) { if let data = try? JSONEncoder().encode(state) { put(data, "state") } }

    /// How the widget's last update went, for the settings of the app.
    struct Report: Codable { var date: Date; var seconds: Double; var text: String }
    static var report: Report? {
        get { data("report").flatMap { try? JSONDecoder().decode(Report.self, from: $0) } }
        set { if let newValue, let data = try? JSONEncoder().encode(newValue) { put(data, "report") } }
    }

    private static func data(_ account: String) -> Data? {
        guard let name = group.name else { return nil }
        var result: CFTypeRef?
        let q = query(account, name).merging([kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]) { $1 }
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess, let packed = result as? Data else { return nil }
        return try? (packed as NSData).decompressed(using: .zlib) as Data
    }

    private static func put(_ data: Data, _ account: String) {
        guard let name = group.name, let packed = try? (data as NSData).compressed(using: .zlib) as Data else { return }
        let q = query(account, name) as CFDictionary
        if SecItemUpdate(q, [kSecValueData as String: packed] as CFDictionary) == errSecItemNotFound {
            SecItemAdd(query(account, name).merging([kSecValueData as String: packed, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock]) { $1 } as CFDictionary, nil)
        }
    }
}
