import Foundation

struct SeriesUpdateItem: Identifiable, Hashable {
    let seriesId: String
    let seriesName: String
    let season: String
    let releasedEpisode: String
    let chosenVoiceActing: String
    let isChosenVoiceActingPremium: Bool
    let tracked: Bool
    /// Which one of the lines alike in everything on its day.
    var copy = 0

    /// The same after the feed is read anew, so that a list already shown stays in its place.
    var id: String { [seriesId, season, releasedEpisode, chosenVoiceActing, String(copy)].joined(separator: "|") }

    init(seriesId: String, seriesName: String, season: String, releasedEpisode: String, chosenVoiceActing: String, isChosenVoiceActingPremium: Bool, tracked: Bool) {
        self.seriesId = seriesId
        self.seriesName = seriesName
        self.season = season
        self.releasedEpisode = releasedEpisode
        self.chosenVoiceActing = chosenVoiceActing
        self.isChosenVoiceActingPremium = isChosenVoiceActingPremium
        self.tracked = tracked
    }
}

extension SeriesUpdateItem {
    /// «(2 сезон)», «5 серия» by number.
    var place: EpisodePlace? { EpisodePlace(season: season, episode: releasedEpisode) }
}
