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
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 24) {
                    Toggle("Только мои сериалы", isOn: $store.onlyMine.sending(\.onlyMineChanged))
                    if groups.isEmpty { EmptyMessage(text: "Новых серий нет", symbol: "bell") }
                    ForEach(groups) { group in
                        Text(verbatim: group.date)
                            .font(.headline)
                            .padding(.top, 20)
                        ForEach(group.releasedEpisodes) { row($0) }
                    }
                }
            }
            .scrollClipDisabled()
        }
        .onAppear { store.send(.onAppear) }
    }

    private func row(_ item: SeriesUpdateItem) -> some View {
        let isWatched = store.state.isWatched(item)
        return Button {
            openRoute(.details(MovieSimple(movieId: item.seriesId, name: item.seriesName)))
        } label: {
            HStack(spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: item.seriesName)
                    Text(verbatim: [item.season.withoutBrackets, item.releasedEpisode, item.chosenVoiceActing.withoutBrackets].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer()
                if store.state.isMine(item) {
                    Image(systemName: "star.fill")
                        .accessibilityLabel("Вы смотрите")
                }
                if isWatched {
                    Image(systemName: "checkmark.circle.fill")
                        .accessibilityLabel("Просмотрена")
                }
            }
        }
        .opacity(isWatched ? 0.6 : 1)
    }
}
