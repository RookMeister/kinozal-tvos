import ComposableArchitecture
import Defaults
import SwiftUI

/// The chosen voice-over, and a page with all of them.
struct VoiceButton: View {
    @Bindable var store: StoreOf<MovieSelectionFeature>
    let actings: [MovieVoiceActing]
    /// The site's «рейтинг озвучек»: each voice-over's share of the viewers.
    let popularity: [MovieVoiceActingRating]

    @State private var isShown = false

    var body: some View {
        Button {
            isShown = true
        } label: {
            Label("Озвучка: \(store.selectedActing?.name ?? "")", systemImage: "person.wave.2")
        }
        .fullScreenCover(isPresented: $isShown) {
            VoicesPage(store: store, actings: actings, popularity: popularity) { acting in
                isShown = false
                if acting != store.selectedActing { store.selectedActing = acting }
            }
        }
    }
}

/// The voice-overs, each with the seasons it has. They stay in the site's order as the seasons come in: a row that moved
/// would take the focus with it.
private struct VoicesPage: View {
    let store: StoreOf<MovieSelectionFeature>
    let actings: [MovieVoiceActing]
    let popularity: [MovieVoiceActingRating]
    let choose: (MovieVoiceActing) -> Void

    @Default(.isUserPremium) private var isUserPremium
    @FocusState private var focus: MovieVoiceActing.ID?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Text("Озвучка")
                    .font(.title2.bold())
                // Its place is kept: the rows don't move when it's done.
                Text("Узнаём сезоны…")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .opacity(store.isReadingVoices ? 1 : 0)
                    .accessibilityHidden(!store.isReadingVoices)
                    .padding(.bottom, 24)
                ForEach(actings) { acting in
                    Button { choose(acting) } label: { row(acting) }
                        .focused($focus, equals: acting.id)
                        .accessibilityAddTraits(acting == store.selectedActing ? .isSelected : [])
                }
            }
            .frame(width: 1100)
            .padding(.vertical, 60)
            .frame(maxWidth: .infinity)
        }
        .coverBackground()
        .defaultFocus($focus, store.selectedActing?.id)
        .onAppear { store.send(.voicesOpened) }
        .onDisappear { store.send(.voicesClosed) }
    }

    private func row(_ acting: MovieVoiceActing) -> some View {
        HStack(spacing: 24) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: acting.name)
                if let seasons = seasons(acting) {
                    Text(verbatim: seasons)
                        .font(.caption)
                        .opacity(0.7)
                }
            }
            .lineLimit(1)
            Spacer()
            if let detail = detail(acting) {
                Text(verbatim: detail)
                    .font(.callout)
                    .opacity(0.7)
                    .lineLimit(1)
            }
            Image(systemName: "checkmark")
                .opacity(acting == store.selectedActing ? 1 : 0)
                .accessibilityHidden(true)
        }
    }

    /// «сезоны 1–2», and «нет сезона 3» when it's the one you're on.
    private func seasons(_ acting: MovieVoiceActing) -> String? {
        guard let known = store.voiceSeasons[acting.translatorId] else { return nil }
        var parts = [known.text].compactMap { $0 }
        if let season = store.selectedSeason, !known.has(season.seasonId) {
            parts.append(Int(season.name) == nil ? "нет «\(season.name)»" : "нет сезона \(season.name)")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// «42% · с рекламой».
    private func detail(_ acting: MovieVoiceActing) -> String? {
        var parts: [String] = []
        if let percent = popularity.first(where: { $0.name == acting.name })?.percent {
            parts.append(percent < 1 ? "<1%" : "\(Int(percent.rounded()))%")
        }
        if acting.isAds == "1" { parts.append("с рекламой") }
        if acting.isCamrip == "1" { parts.append("CAMRip") }
        if acting.isDirector == "1" { parts.append("реж. версия") }
        if acting.isPremium, isUserPremium == nil { parts.append("Premium") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
