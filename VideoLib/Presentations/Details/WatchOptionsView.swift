import ComposableArchitecture
import Defaults
import SwiftUI

/// The voice-overs, and for a series its seasons and episodes. An episode's tile starts it at once.
struct WatchOptionsView: View {
    @Bindable var store: StoreOf<MovieSelectionFeature>
    /// The site's «рейтинг озвучек»: each voice-over's share of the viewers.
    let popularity: [MovieVoiceActingRating]
    let play: (MovieEpisode) -> Void

    @Default(.isUserPremium) private var isUserPremium

    private var actings: [MovieVoiceActing] { store.details?.voiceActing ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 30) {
            HStack(spacing: 30) {
                if actings.count > 1, store.selectedActing != nil {
                    Menu {
                        Picker("Озвучка", selection: $store.selectedActing) {
                            ForEach(actings) { Text(verbatim: name($0)).tag(MovieVoiceActing?.some($0)) }
                        }
                    } label: {
                        Label("Озвучка: \(store.selectedActing?.name ?? "")", systemImage: "person.wave.2")
                    }
                }
                if let seasons = store.seasons, seasons.count > 1 {
                    Menu {
                        Picker("Сезон", selection: $store.selectedSeason) {
                            ForEach(seasons) { Text(verbatim: HistoryText.numbered($0.name, "сезон")).tag(MovieSeason?.some($0)) }
                        }
                    } label: {
                        Label(HistoryText.numbered(store.selectedSeason?.name ?? "", "сезон"), systemImage: "square.stack")
                    }
                }
                if let movie = store.movie, movie.getAvailableQualities().count > 1 {
                    Menu {
                        Picker("Качество", selection: $store.selectedQuality) {
                            ForEach(movie.getAvailableQualities().reversed(), id: \.self) { Text(verbatim: $0).tag(String?.some($0)) }
                        }
                    } label: {
                        Label(store.selectedQuality ?? "Качество", systemImage: "slider.horizontal.3")
                    }
                }
            }
            .font(.callout)
            .buttonBorderShape(.capsule)
            .focusSection()

            if store.details?.series != nil {
                if let season = store.selectedSeason {
                    episodes(season)
                } else if store.error == nil {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
        }
    }

    /// «Дубляж · 42% · с рекламой».
    private func name(_ acting: MovieVoiceActing) -> String {
        var parts = [acting.name]
        if let percent = popularity.first(where: { $0.name == acting.name })?.percent {
            parts.append(percent < 1 ? "<1%" : "\(Int(percent.rounded()))%")
        }
        if acting.isAds == "1" { parts.append("с рекламой") }
        if acting.isCamrip == "1" { parts.append("CAMRip") }
        if acting.isDirector == "1" { parts.append("реж. версия") }
        if acting.isPremium, isUserPremium == nil { parts.append("Premium") }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func episodes(_ season: MovieSeason) -> some View {
        let schedule = EpisodeSchedule(store.details?.schedule)

        if let next = schedule.nextRelease(season: season) {
            Label {
                Text(verbatim: next)
            } icon: {
                Image(systemName: "calendar")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: Metrics.gap) {
                    ForEach(season.episodes) { episode in
                        let isWatched = store.state.isWatched(season, episode)
                        EpisodeTile(
                            episode: episode,
                            name: schedule.entry(season: season.seasonId, episode: episode.episodeId)?.name,
                            date: schedule.entry(season: season.seasonId, episode: episode.episodeId)?.date,
                            isCurrent: episode == store.selectedEpisode,
                            isWatched: isWatched,
                            progress: store.state.progress(season, episode)
                        ) {
                            play(episode)
                        }
                        .contextMenu {
                            Button(isWatched ? "Снять отметку «Просмотрено»" : "Отметить просмотренной") {
                                store.send(.setWatched(!isWatched, season, episode))
                            }
                        }
                    }
                }
            }
            .scrollClipDisabled()
            // Opens at the episode you're on, not at the season's first.
            .onChange(of: store.selectedEpisode?.id, initial: true) { _, id in
                if let id { proxy.scrollTo(id, anchor: .center) }
            }
        }
        .id(season.id)
        .focusSection()
    }
}

/// An episode, four to a row as in the TV app: its number, name and day, ticked once watched, with a bar for how far you got.
struct EpisodeTile: View {
    let episode: MovieEpisode
    let name: String?
    var date: String?
    let isCurrent: Bool
    let isWatched: Bool
    let progress: Double?
    let play: () -> Void

    private static let size = CGSize(width: 400, height: 225)

    var body: some View {
        Button(action: play) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(verbatim: HistoryText.numbered(episode.episodeId, "серия"))
                        .font(.headline)
                    Spacer()
                    if isWatched {
                        Image(systemName: "checkmark.circle.fill")
                            .accessibilityLabel("Просмотрена")
                    } else if isCurrent {
                        Image(systemName: "play.circle.fill")
                            .accessibilityLabel("Вы здесь")
                    }
                }
                Text(verbatim: name ?? "")
                    .font(.callout)
                    .lineLimit(2)
                Spacer(minLength: 0)
                if let date, !date.isEmpty {
                    Text(verbatim: date)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if let progress { ProgressView(value: progress).tint(Color(.accent)) }
            }
            .padding(28)
            .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
            .opacity(isWatched && !isCurrent ? 0.6 : 1)
            .background(.white.opacity(0.12))
            .clipShape(.rect(cornerRadius: 32))
            .hoverEffect(.highlight)
        }
        .buttonStyle(.borderless)
    }
}
