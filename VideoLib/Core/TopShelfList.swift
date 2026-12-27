import Foundation

/// «Продолжить просмотр» as the Apple TV's Home Screen has it: the app leaves the list, the extension (`TopShelf`) shows
/// it. Built into both.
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
    private static let key = "top_shelf"
    private static var shared: UserDefaults? { UserDefaults(suiteName: "group.com.kinozal.tv") }

    static func read() -> [Item] {
        shared?.data(forKey: key).flatMap { try? JSONDecoder().decode([Item].self, from: $0) } ?? []
    }

    /// Whether it's another list than before.
    static func write(_ items: [Item]) -> Bool {
        guard items != read(), let data = try? JSONEncoder().encode(items) else { return false }
        shared?.set(data, forKey: key)
        return true
    }

    /// What a link of the Home Screen's asks for.
    static func opened(_ link: URL) -> (id: String, plays: Bool)? {
        guard link.scheme == scheme, let parts = URLComponents(url: link, resolvingAgainstBaseURL: false), ["play", "title"].contains(parts.host),
              let id = parts.queryItems?.first(where: { $0.name == "id" })?.value, !id.isEmpty
        else { return nil }
        return (id, parts.host == "play")
    }
}
