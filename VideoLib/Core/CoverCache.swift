import Foundation
import Observation

/// The addresses of the full covers, by title. The site's lists have only thumbnails 166 pixels wide, and the full one is
/// told by the title's page alone: what the pages opened anyway have said is kept, and none is opened for its cover.
@MainActor
@Observable
final class CoverCache {
    static let shared = CoverCache()

    private static let limit = 3000
    nonisolated private static let file = URL.cachesDirectory.appending(path: "covers.json")

    private var covers: [String: String]
    @ObservationIgnored private var saving: Task<Void, Never>?

    private init() {
        covers = (try? JSONDecoder().decode([String: String].self, from: Data(contentsOf: Self.file))) ?? [:]
    }

    subscript(id: String?) -> String? { id.flatMap { covers[$0] } }

    func save(_ cover: String, for id: String?) {
        guard let id, !cover.isEmpty, covers[id] != cover else { return }
        if covers.count >= Self.limit, let any = covers.keys.first { covers[any] = nil }
        covers[id] = cover
        // Several in a row are written once.
        saving?.cancel()
        saving = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            let covers = covers
            await Task.detached(priority: .utility) {
                try? JSONEncoder().encode(covers).write(to: Self.file, options: .atomic)
            }.value
        }
    }
}
