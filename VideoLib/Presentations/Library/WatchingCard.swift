import SwiftUI

/// A title in the library: where you are, what's left, and how far this Apple TV got.
struct WatchingCard: View {
    let movie: MovieWatchLater

    @Environment(\.kpWatchHistory) private var history

    private var progress: WatchHistory? { movie.progress(in: history) }

    private var note: String {
        if movie.watched { return "Просмотрено" }
        let info = movie.watchingInfo.trim()
        // The episode is on the poster already.
        let line = movie.place != nil ? movie.voice : info.isEmpty ? movie.years : info
        return [line, progress?.remainingText].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// «2 сезон, 5 серия» and «Ещё 3 серии». Too long for the poster, it breaks after the season.
    private var place: [String] {
        guard !movie.watched else { return [] }
        return [movie.place.map { "\($0.season)\u{a0}сезон, \($0.episode)\u{a0}серия" }, movie.episodesLeft].compactMap { $0 }
    }

    var body: some View {
        PosterCard(movie: movie.simple, note: note, progress: progress?.fraction, place: place, isDimmed: movie.watched)
    }
}

extension MovieWatchLater {
    /// This Apple TV's progress, only if it's for where the site says you are: watched on elsewhere since, a bar for an
    /// earlier episode would be wrong.
    func progress(in history: KPWatchHistory) -> WatchHistory? {
        guard !watched, let entry = history[watchLaterId.id], entry.fraction != nil else { return nil }
        guard let place else { return entry }
        return EpisodePlace(season: entry.season, episode: entry.episode) == place ? entry : nil
    }
}
