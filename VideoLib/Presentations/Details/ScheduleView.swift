import ComposableArchitecture
import SwiftUI

/// «Выход серий»: opens the site's whole schedule of the series.
struct ScheduleButton: View {
    let title: String
    let schedule: [SeriesScheduleGroup]
    /// Where the season you're in, the episodes out and the ticks come from; nil when there's nothing to play yet.
    let selection: StoreOf<MovieSelectionFeature>?

    @State private var isShown = false

    var body: some View {
        Button {
            isShown = true
        } label: {
            Label("Выход серий", systemImage: "calendar")
        }
        .buttonBorderShape(.capsule)
        .fullScreenCover(isPresented: $isShown) {
            ScheduleView(title: title, schedule: schedule, selection: selection)
                .coverBackground()
        }
    }
}

/// One season at a time, the newest episode first: its name, day, whether it's out and whether it's watched. Pressed, a line
/// marks its episode, where the chosen voice-over has it.
private struct ScheduleView: View {
    private struct Row: Identifiable {
        let item: SeriesScheduleItem
        let place: EpisodePlace
        let day: Date?
        var id: UUID { item.id }
    }

    private struct Season: Identifiable {
        let number: Int
        let rows: [Row]
        var id: Int { number }
    }

    private let title: String
    private let seasons: [Season]
    private let selection: StoreOf<MovieSelectionFeature>?

    @State private var chosen: Int?

    init(title: String, schedule: [SeriesScheduleGroup], selection: StoreOf<MovieSelectionFeature>?) {
        self.title = title
        self.selection = selection
        let rows = schedule.flatMap(\.items).compactMap { item in
            EpisodePlace(item.title).map { Row(item: item, place: $0, day: ReleaseDay.parse(item.releaseDate)) }
        }
        seasons = Dictionary(grouping: rows, by: \.place.season)
            .map { Season(number: $0.key, rows: $0.value.sorted { $0.place > $1.place }) }
            .sorted { $0.number > $1.number }
    }

    /// The season you're in, until another is picked; the latest one when the schedule doesn't have it.
    private var season: Season? {
        let wanted = chosen ?? selection?.selectedSeason.flatMap { Int($0.seasonId) }
        return seasons.first { $0.number == wanted } ?? seasons.first
    }

    var body: some View {
        if let season {
            MediaList {
                Text(verbatim: title)
                    .font(.title2.bold())
                    .lineLimit(1)
                if seasons.count > 1 {
                    Menu("\(season.number) сезон") {
                        Picker("Сезон", selection: Binding { season.number } set: { chosen = $0 }) {
                            ForEach(seasons) { Text(verbatim: "\($0.number) сезон").tag($0.number) }
                        }
                    }
                    .focusSection()
                }
                ForEach(season.rows) { line($0) }
            }
        } else {
            EmptyMessage(text: "Дат выхода пока нет", symbol: "calendar")
        }
    }

    private func line(_ row: Row) -> some View {
        let playable = episode(row.place)
        let isWatched = playable.map { selection?.state.isWatched($0.season, $0.episode) == true } ?? false
        // Today's is out only once it's on the site.
        let isOut = playable != nil || row.day.map { $0 < Calendar.current.startOfDay(for: .now) } ?? false
        let names = [row.item.russianEpisodeName, row.item.originalEpisodeName ?? ""].filter { !$0.isEmpty }

        return MediaRow(title: names.first.map { "\(row.place.episode) серия · \($0)" } ?? "\(row.place.episode) серия", detail: names.dropFirst().joined()) {
            // The store has the voice-over's own episode: one it doesn't have can't be marked.
            if let playable { selection?.send(.setWatched(!isWatched, playable.season, playable.episode)) }
        } trailing: {
            Text(verbatim: row.item.releaseDate)
            Label(isOut ? "Вышла" : "Ожидается", systemImage: isOut ? "checkmark" : "clock")
            if playable != nil {
                Image(systemName: isWatched ? "eye.fill" : "eye.slash")
                    .accessibilityLabel(Text(verbatim: isWatched ? "Просмотрена" : "Не просмотрена"))
            }
        }
    }

    /// The episode in the chosen voice-over, if it has it.
    private func episode(_ place: EpisodePlace) -> (season: MovieSeason, episode: MovieEpisode)? {
        guard let season = selection?.seasons?.first(where: { Int($0.seasonId) == place.season }),
              let episode = season.episodes.first(where: { Int($0.episodeId) == place.episode })
        else { return nil }
        return (season, episode)
    }
}
