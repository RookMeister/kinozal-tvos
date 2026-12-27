import Foundation

struct SeriesUpdateGroup: Identifiable, Hashable {
    let date: String
    let releasedEpisodes: [SeriesUpdateItem]

    /// The same after the feed is read anew, so that a list already shown stays in its place.
    var id: String { date }

    init(date: String, releasedEpisodes: [SeriesUpdateItem]) {
        self.date = date
        self.releasedEpisodes = releasedEpisodes
    }
}
