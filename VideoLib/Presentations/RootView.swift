import ComposableArchitecture
import Defaults
import SQLiteData
import SwiftUI
import TVServices

/// The first launch asks for the site's address; after that, the app's sections, and over them the pages opened from
/// them.
struct RootView: View {
    @Bindable var store: StoreOf<AppFeature>

    @FetchAll(Viewing.all) private var viewings: [Viewing]
    @Default(.placesForgottenAt) private var placesForgottenAt
    @Default(.watchingOverrides) private var watchingOverrides
    /// What was last played of each title, read from the journal as it changes.
    @State private var history = KPWatchHistory()

    @Default(.isLoggedIn) private var isLoggedIn
    @Default(.historyAccount) private var historyAccount
    @Default(.isUserPremium) private var isUserPremium
    @Default(.premiumGate) private var premiumGate
    @Default(.mirror) private var mirror
    @Default(.siteBan) private var siteBan
    @Environment(\.scenePhase) private var scenePhase
    @Namespace private var posterSpace

    var body: some View {
        watched
            .playerStage()
            .fullScreenCover(item: $store.scope(state: \.destination?.signIn, action: \.destination.signIn)) { store in
                SignInView(store: store)
            }
            .confirmationDialog("Выйти из аккаунта?", isPresented: $store.isSignOutPresented, titleVisibility: .visible) {
                Button("Выйти") { store.send(.signOutConfirmed) }
                Button("Отмена", role: .cancel) {}
            } message: {
                Text("История этого аккаунта вернётся, когда вы войдёте снова.")
            }
            .alert($store.scope(state: \.alert, action: \.alert))
            .alert("История просмотров не открылась", isPresented: isHistoryTrouble) {} message: {
                Text("Файл истории на этой приставке повреждён или занят. То, что записал сайт, загрузится снова.")
            }
            .task { store.send(.appLaunched) }
            .onOpenURL { link in
                guard let (id, plays) = TopShelfList.opened(link) else { return }
                let movie = MovieSimple(movieId: id)
                PlayerStage.shared.leave()
                store.send(.shelfOpened(plays ? .watch(movie) : .details(movie)))
            }
    }

    /// The pages with what watches the account and the journal. Apart from `body`: all in one, the compiler may give up
    /// on it.
    private var watched: some View {
        pages
            .environment(\.kpWatchHistory, history)
            .environment(\.openRoute, openRoute)
            .environment(\.posterSpace, posterSpace)
            .onChange(of: history, initial: true) { store.send(.watchingLater(.historyChanged(history))) }
            .onChange(of: viewings, initial: true) {
                readHistory()
                store.send(.journalChanged)
            }
            .onChange(of: placesForgottenAt) { readHistory() }
            .onChange(of: watchingOverrides) { store.send(.watchingLater(.overridesChanged(watchingOverrides))) }
            .onChange(of: shelf, initial: true) {
                if let shelf, TopShelfList.write(shelf) { TVTopShelfContentProvider.topShelfContentDidChange() }
            }
            // Signed in or out, or straight in to another account.
            .onChange(of: isLoggedIn ? historyAccount ?? "" : nil) { old, new in
                // Before its page is gone. An account only now known by name is the same one.
                if new == nil || old?.isEmpty == false { PlayerStage.shared.closeAll() }
                store.send(.loggedInChanged(isLoggedIn))
            }
            // Any page of the site says how much premium is left: when that no longer fits, it's checked.
            .onChange(of: isUserPremium) { _, days in
                if isLoggedIn, (days != nil) != (premiumGate == .open) { store.send(.checkPremium) }
            }
            .onChange(of: siteBan == nil) { _, isOpen in
                if isOpen { store.send(.siteOpened) }
            }
            .onChange(of: mirror) { store.send(.siteAddressChanged) }
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                // Bought on the phone meanwhile, maybe.
                case .active:
                    if isPremiumGateShown { store.send(.checkPremium) }
                    Task { await HistorySync.shared.sync() }
                // The system may end the app any moment now.
                case .background: leave()
                default: break
                }
            }
    }

    /// «Продолжить просмотр» for the Home Screen; nil until it's known.
    private var shelf: [TopShelfList.Item]? {
        guard isLoggedIn else { return [] }
        guard store.watchingLater.movies.data != nil else { return nil }
        return store.watchingLater.continueWatching.prefix(12).map { movie in
            let place = movie.place.map { ["\($0.season) сезон", "\($0.episode) серия"].joined(separator: ", ") }
            return TopShelfList.Item(
                id: movie.watchLaterId,
                title: [movie.name, place].compactMap { $0 }.joined(separator: " · "),
                poster: CoverCache.shared[movie.watchLaterId.id] ?? movie.cover,
                progress: movie.progress(in: history)?.fraction
            )
        }
    }

    /// Where the player is goes to the journal and on to the other devices, while the system still gives the time.
    private func leave() {
        let time = UIApplication.shared.beginBackgroundTask()
        Task {
            // No time left for «Отменить».
            await store.send(.watchingLater(.removalTimeIsUp)).finish()
            await ViewingLog.recordPlaying()
            await HistorySync.shared.sync()
            UIApplication.shared.endBackgroundTask(time)
        }
    }

    private var isHistoryTrouble: Binding<Bool> {
        Binding { AppUI.shared.historyTrouble != nil } set: { if !$0 { AppUI.shared.historyTrouble = nil } }
    }

    @ViewBuilder
    private var pages: some View {
        if SiteAddress.isConfigured(mirror) {
            sections
                // The library's titles are changed from Home and their own pages too, so what went wrong is told here.
                .alert($store.scope(state: \.watchingLater.alert, action: \.watchingLater.alert))
        } else {
            OnboardingView()
        }
    }

    private var sections: some View {
        TabView(selection: Binding { store.selectedTab } set: { store.send(.tabChosen($0)) }) {
            // No `TabSection`: with one, a move to the left past the page's edge doesn't open the menu.
            ForEach(Tabs.menu) { tab($0) }
        }
        .tabViewStyle(.sidebarAdaptable)
        // From the menu «Назад» closes the app, also with a page open over the section: that page goes first.
        .onExitCommand(perform: store.path.isEmpty ? nil : { store.send(.backFromMenu) })
        .overlay(alignment: .bottom) {
            // A title's page says it itself.
            if let siteBan, store.path.isEmpty { SiteClosedBar(ban: siteBan) }
        }
        .overlay(alignment: .bottom) {
            if let removal = store.watchingLater.removal {
                RemovalBar(name: removal.name) {
                    store.send(.watchingLater(.removalUndone), animation: .easeInOut)
                } close: {
                    store.send(.watchingLater(.removalTimeIsUp), animation: .easeInOut)
                }
                // Another title: the focus comes to its button anew.
                .id(removal.watchLaterId)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    private func tab(_ tab: Tabs) -> some TabContent<Tabs> {
        Tab(tab.title, systemImage: tab.image, value: tab) {
            // Inside the menu, not around it: from a page opened over the section a move to the left opens the menu as well.
            if let pages = store.scope(state: \.pages[id: tab], action: \.pages[id: tab]) {
                PagesStack(store: pages) { root(for: tab) } page: { opened($0) }
            }
        }
    }

    private func opened(_ path: StoreOf<AppFeature.Path>) -> some View {
        Group {
            if isPremiumGateShown {
                premiumGateView
            } else {
                page(path)
            }
        }
        // The stack doesn't hand its environment down to the pages pushed on it.
        .environment(\.kpWatchHistory, history)
        .environment(\.openRoute, openRoute)
        .environment(\.posterSpace, posterSpace)
        // On the destination itself: from inside it the stack may not see it.
        .grownFromPoster(card(of: path), in: posterSpace)
    }

    @ViewBuilder
    private func root(for tab: Tabs) -> some View {
        // Signed out, the site isn't asked: its sections only ask to sign in.
        if !isLoggedIn, tab.needAccount || tab.needsSite {
            ErrorView(message: "Войдите в аккаунт", signIn: true) {}
        } else if isPremiumGateShown, tab.needsSite {
            premiumGateView
        } else {
            section(tab)
        }
    }

    @ViewBuilder
    private func section(_ tab: Tabs) -> some View {
        switch tab {
        case .home:
            HomeView(store: store.scope(state: \.home, action: \.home), library: store.scope(state: \.watchingLater, action: \.watchingLater))
        case .search:
            SearchView(store: store.scope(state: \.search, action: \.search))
        case .catalog:
            CatalogView(store: store.scope(state: \.catalog, action: \.catalog))
        case .collections:
            CollectionsView(store: store.scope(state: \.collections, action: \.collections))
        case .watchingLater:
            LibraryView(store: store.scope(state: \.watchingLater, action: \.watchingLater))
        case .bookmarks:
            BookmarksView(store: store.scope(state: \.bookmarks, action: \.bookmarks))
        case .history:
            HistoryView()
        case .recap:
            RecapView()
        case .upcoming:
            UpcomingView(store: store.scope(state: \.watchingLater, action: \.watchingLater))
        case .newEpisodes:
            NewEpisodesView(store: store.scope(state: \.seriesUpdates, action: \.seriesUpdates))
        case .settings:
            SettingsView()
        }
    }

    @ViewBuilder
    private func page(_ path: StoreOf<AppFeature.Path>) -> some View {
        switch path.case {
        case let .details(details):
            DetailsView(store: details, library: store.scope(state: \.watchingLater, action: \.watchingLater))
        case let .list(store):
            ListView(store: store)
        case let .person(store):
            PersonView(store: store)
        }
    }

    /// The card a title's page was opened from.
    private func card(of store: StoreOf<AppFeature.Path>) -> UUID? {
        if case let .details(store) = store.case { store.card } else { nil }
    }

    private var openRoute: OpenRoute {
        OpenRoute(id: ObjectIdentifier(store)) { [store] in store.send(.pushRoute($0)) }
    }

    private func readHistory() {
        history = KPWatchHistory(byId: WatchHistory.byTitle(viewings, forgotten: placesForgottenAt))
    }

    private var isPremiumGateShown: Bool {
        isLoggedIn && premiumGate != .open
    }

    private var premiumGateView: some View {
        PremiumGateView(gate: premiumGate, isChecking: store.isCheckingPremium, error: store.premiumError) {
            store.send(.checkPremium)
        }
    }
}

/// A section and the pages opened from it.
private struct PagesStack<Root: View, Page: View>: View {
    @Bindable var store: StoreOf<AppFeature.Pages>
    @ViewBuilder let root: () -> Root
    @ViewBuilder let page: (StoreOf<AppFeature.Path>) -> Page

    var body: some View {
        NavigationStack(path: $store.scope(state: \.path, action: \.path)) { root() } destination: { page($0) }
    }
}
