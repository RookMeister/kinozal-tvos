import Defaults
import Foundation

/// Home's first screen as it last was, the banner and the shelf under it: shown at launch until the site answers.
struct HomeSnapshot: Codable, Equatable {
    /// Another address may be another site.
    let site: URL
    let movies: [MovieSimple]
    let hero: [MovieDetailed]
    /// When the site gave the shelf.
    var came: Date?

    private static let file = URL.cachesDirectory.appending(path: "home.json")

    static func read() -> Self? {
        guard let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(Self.self, from: data) else { return nil }
        return saved.site == Defaults[.mirror] && !saved.movies.isEmpty ? saved : nil
    }

    func save() {
        try? JSONEncoder().encode(self).write(to: Self.file, options: .atomic)
    }

    /// The site's new titles; those that were here keep their identity, so the focus stays on its poster.
    static func keepingIds(_ movies: [MovieSimple], from old: [MovieSimple]) -> [MovieSimple] {
        var known: [String: UUID] = [:]
        for movie in old where known[movie.movieId] == nil { known[movie.movieId] = movie.id }
        return movies.map { movie in
            // Once each: a title may be on the shelf twice.
            guard let id = known.removeValue(forKey: movie.movieId) else { return movie }
            return MovieSimple(movieId: movie.movieId, name: movie.name, details: movie.details, poster: movie.poster, cat: movie.cat, info: movie.info, id: id)
        }
    }
}
