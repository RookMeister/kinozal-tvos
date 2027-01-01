import Foundation
import Security

/// «Продолжить просмотр» as the Apple TV's Home Screen has it: the app leaves the list, the extension (`TopShelf`) shows
/// it. Built into both. It's handed over in the keychain: the two share nothing else when signed with a free account.
enum TopShelfList {
    struct Item: Codable, Equatable {
        /// The title's path on the site.
        let id: String
        let title: String
        let poster: String?
        /// How far in, 0…1.
        let progress: Double?

        /// Opens the title in the app; `plays`: and goes on with it.
        func link(plays: Bool) -> URL? {
            var link = URLComponents()
            link.scheme = TopShelfList.scheme
            link.host = plays ? "play" : "title"
            link.queryItems = [URLQueryItem(name: "id", value: id)]
            return link.url
        }
    }

    static let scheme = "kinozal"

    /// The extension's only keychain group, and the app's second: its tokens are in its own.
    private static var record: [CFString: Any] {
        var record: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "top_shelf", kSecAttrAccount: "list"]
        record[kSecAttrAccessGroup] = Bundle.main.object(forInfoDictionaryKey: "TopShelfKeychainGroup") as? String
        return record
    }

    static func read() -> [Item] {
        var found: CFTypeRef?
        guard SecItemCopyMatching(record.merging([kSecReturnData: true]) { $1 } as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return [] }
        return (try? JSONDecoder().decode([Item].self, from: data)) ?? []
    }

    /// Whether it's another list than before.
    static func write(_ items: [Item]) -> Bool {
        guard items != read(), let data = try? JSONEncoder().encode(items) else { return false }
        let value: [CFString: Any] = [kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let status = SecItemUpdate(record as CFDictionary, value as CFDictionary)
        return (status == errSecItemNotFound ? SecItemAdd(record.merging(value) { $1 } as CFDictionary, nil) : status) == errSecSuccess
    }

    /// What a link of the Home Screen's asks for.
    static func opened(_ link: URL) -> (id: String, plays: Bool)? {
        guard link.scheme == scheme, let parts = URLComponents(url: link, resolvingAgainstBaseURL: false), ["play", "title"].contains(parts.host),
              let id = parts.queryItems?.first(where: { $0.name == "id" })?.value, !id.isEmpty
        else { return nil }
        return (id, parts.host == "play")
    }
}
