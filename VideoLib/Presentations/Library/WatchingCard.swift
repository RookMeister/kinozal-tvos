import SwiftUI

/// A title in the library: where you are, what's left, and how far this Apple TV got.
struct WatchingCard: View {
    let movie: MovieWatchLater

    @Environment(\.kpWatchHistory) private var history

    /// This Apple TV's progress, only if it's for where the site says you are: watched on elsewhere since, a bar for an
    /// earlier episode would be wrong.
    private var progress: WatchHistory? {
        guard !movie.watched, let entry = history[movie.watchLaterId.id], entry.fraction != nil else { return nil }
        guard let place = movie.place else { return entry }
        return EpisodePlace(season: entry.season, episode: entry.episode) == place ? entry : nil
    }

    private var note: String {
        if movie.watched { return "Просмотрено" }
        let info = movie.watchingInfo.trim()
        return [info.isEmpty ? movie.years : info, progress?.remainingText ?? movie.episodesLeft].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    var body: some View {
        PosterCard(movie: movie.simple, note: note, progress: progress?.fraction, isDimmed: movie.watched)
    }
}
