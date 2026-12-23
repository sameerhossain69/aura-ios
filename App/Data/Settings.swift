import AuraCore
import Foundation
import Security

@MainActor @Observable
final class Settings {
    private let d = UserDefaults.standard
    var name: String { didSet { d.set(name, forKey: "name") } }
    var confirmNewItems: Bool { didSet { d.set(confirmNewItems, forKey: "confirm") } }
    var speakReplies: Bool { didSet { d.set(speakReplies, forKey: "speak") } }
    var morning: Clock? { didSet { d.set(morning?.description ?? "", forKey: "morning") } }
    var evening: Clock? { didSet { d.set(evening?.description ?? "", forKey: "evening") } }
    var eventReminders: [Int] { didSet { d.set(eventReminders, forKey: "eventReminders") } }
    var ring: Bool { didSet { d.set(ring, forKey: "ring") } }
    var showCalendar: Bool { didSet { d.set(showCalendar, forKey: "calendar") } }
    var asked: Bool { didSet { d.set(asked, forKey: "asked") } }
    var server: String { didSet { d.set(server, forKey: "server") } }
    /// The server's change number up to which this phone is current.
    var cursor: Int { didSet { d.set(cursor, forKey: "cursor") } }

    init() {
        func time(_ k: String, _ standard: Clock) -> Clock? { UserDefaults.standard.string(forKey: k).map { Clock($0) } ?? standard }
        func on(_ k: String) -> Bool { UserDefaults.standard.object(forKey: k) as? Bool ?? true }
        name = d.string(forKey: "name") ?? ""; confirmNewItems = on("confirm"); speakReplies = on("speak"); morning = time("morning", Clock(7, 30)); evening = time("evening", Clock(21, 0))
        eventReminders = d.array(forKey: "eventReminders") as? [Int] ?? [30]; ring = on("ring"); showCalendar = d.bool(forKey: "calendar"); asked = d.bool(forKey: "asked")
        server = d.string(forKey: "server") ?? ""; cursor = d.integer(forKey: "cursor")
    }

    func reset() {
        name = ""; confirmNewItems = true; speakReplies = true; morning = Clock(7, 30); evening = Clock(21, 0); eventReminders = [30]; ring = true; showCalendar = false; asked = false; server = ""; cursor = 0
    }
}

/// Sign-in tokens live only in the Keychain, on this iPhone, and never in a backup.
enum Keychain {
    private static func query(_ k: String) -> [CFString: Any] { [kSecClass: kSecClassGenericPassword, kSecAttrService: "com.sameerhossain.aura", kSecAttrAccount: k] }

    static func get(_ k: String) -> String? {
        var out: CFTypeRef?
        let q = query(k).merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 }
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    @discardableResult static func set(_ k: String, _ v: String?) -> Bool {
        SecItemDelete(query(k) as CFDictionary)
        guard let v else { return true }
        // Readable after the first unlock, so background sync works while the phone is locked.
        let q = query(k).merging([kSecValueData: Data(v.utf8), kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { $1 }
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }
}
