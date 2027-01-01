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
                if let details = store.details, let schedule = details.schedule, !schedule.isEmpty {
                    ScheduleButton(title: details.nameRussian, schedule: schedule, selection: store)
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
                        let progress = store.state.progress(season, episode)
                        EpisodeTile(
                            episode: episode,
                            name: schedule.entry(season: season.seasonId, episode: episode.episodeId)?.name,
                            date: schedule.entry(season: season.seasonId, episode: episode.episodeId)?.date,
                            isCurrent: episode == store.selectedEpisode,
                            isStarted: progress != nil,
                            isWatched: isWatched,
                            progress: progress
                        ) {
                            play(episode)
                        }
                        .contextMenu {
                            Button(isWatched ? "Снять отметку «Просмотрено»" : "Отметить просмотренной") {
                                store.send(.setWatched(!isWatched, season, episode))
                            }
                        }
                    }
                    ForEach(schedule.announced(after: season), id: \.title) { AnnouncedEpisodeTile(entry: $0) }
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
    /// Left partway, or on now: only then it has the play mark.
    let isStarted: Bool
    let isWatched: Bool
    let progress: Double?
    let play: () -> Void

    static let size = CGSize(width: 400, height: 225)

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
                    } else if isStarted {
                        Image(systemName: "play.circle.fill")
                            .accessibilityLabel("Начата")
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

/// An episode the schedule announces but the voice-over doesn't have yet: outlined, with its day. There's nothing to press,
/// but the remote has to stop at it, or the row wouldn't scroll to it.
private struct AnnouncedEpisodeTile: View {
    let entry: EpisodeSchedule.Entry

    @FocusState private var isFocused: Bool

    /// «26 ноября»; once its day has come, that it isn't here yet.
    private var day: String {
        guard !entry.date.isEmpty else { return "Скоро" }
        let date = EpisodeSchedule.withoutYear(entry.date)
        return EpisodeSchedule.hasAired(entry) ? "Вышла \(date), в этой озвучке ещё нет" : "Выйдет \(date)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: "\(entry.episode) серия")
                .font(.headline)
            Text(verbatim: entry.name ?? "")
                .font(.callout)
                .lineLimit(1)
            Spacer(minLength: 0)
            Text(verbatim: day)
                .font(.caption)
                .lineLimit(2)
        }
        .foregroundStyle(isFocused ? .primary : .secondary)
        .padding(28)
        .frame(width: EpisodeTile.size.width, height: EpisodeTile.size.height, alignment: .topLeading)
        .overlay {
            RoundedRectangle(cornerRadius: 32)
                .strokeBorder(.white.opacity(isFocused ? 0.8 : 0.25), style: StrokeStyle(lineWidth: isFocused ? 4 : 2, dash: [12, 8]))
        }
        .scaleEffect(isFocused ? 1.05 : 1)
        .animation(.easeOut(duration: 0.2), value: isFocused)
        .focusable()
        .focused($isFocused)
        .accessibilityElement(children: .combine)
    }
}
