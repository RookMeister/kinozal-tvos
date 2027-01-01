import ComposableArchitecture
import SwiftUI

/// «Новые серии»: the site's feed, day by day.
struct NewEpisodesView: View {
    @Bindable var store: StoreOf<SeriesUpdatesFeature>

    @Environment(\.openRoute) private var openRoute

    var body: some View {
        LoadedView(state: store.seriesUpdates) {
            store.send(.reload)
        } content: { groups in
            let groups = store.state.visibleGroups(groups)
            MediaList {
                SwitchRow(title: "Только мои сериалы", isOn: $store.onlyMine.sending(\.onlyMineChanged))
                if groups.isEmpty { EmptyMessage(text: "Новых серий нет", symbol: "bell") }
                ForEach(groups) { group in
                    MediaListHeading(text: group.date)
                    ForEach(group.releasedEpisodes) { row($0) }
                }
            }
        }
        .onAppear { store.send(.onAppear) }
    }

    private func row(_ item: SeriesUpdateItem) -> some View {
        let isWatched = store.state.isWatched(item)
        // «(HDrezka Studio (18+))» without the outer brackets keeps the inner pair.
        var voice = item.chosenVoiceActing.withoutBrackets
        if voice.contains("("), !voice.contains(")") { voice += ")" }
        return MediaRow(
            title: item.seriesName,
            detail: [item.season.withoutBrackets, item.releasedEpisode.trim(), voice].filter { !$0.isEmpty }.joined(separator: " · ")
        ) {
            openRoute(.details(MovieSimple(movieId: item.seriesId, name: item.seriesName)))
        } trailing: {
            if store.state.isMine(item) {
                Image(systemName: "star.fill")
                    .accessibilityLabel("Вы смотрите")
            }
            if isWatched {
                Image(systemName: "checkmark.circle.fill")
                    .accessibilityLabel("Просмотрена")
            }
        }
        .opacity(isWatched ? 0.6 : 1)
    }
}
