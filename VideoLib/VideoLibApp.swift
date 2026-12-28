import ComposableArchitecture
import Defaults
import Kingfisher
import SQLiteData
import SwiftUI

@main
struct VideoLibApp: App {
    @State private var cookiesManager: CookiesManager = .shared
    /// Made after `init` has opened the database.
    @State private var store: StoreOf<AppFeature>

    init() {
        prepareDependencies {
            $0.defaultDatabase = AppDatabase.open()
        }
        @Dependency(\.defaultDatabase) var database
        SiteAccount.start(database)
        HistorySync.shared.start()
        Connectivity.shared.start()

        KingfisherManager.shared.defaultOptions += [
            .backgroundDecode,
            // Pictures too, when they are at the site's own address.
            .requestModifier(AnyModifier { SiteAccess.refusal(to: $0.url) == nil ? $0 : nil }),
        ]
        // A full screen of posters doesn't open six connections at once.
        let pictures = URLSessionConfiguration.ephemeral
        pictures.httpMaximumConnectionsPerHost = SitePace.pictureConnections
        ImageDownloader.default.sessionConfiguration = pictures
        // Less than on a Mac: an Apple TV closes an app that takes too much memory.
        ImageCache.default.memoryStorage.config.totalCostLimit = 150 * 1024 * 1024

        _store = State(initialValue: Store(initialState: AppFeature.State()) { AppFeature() })
    }

    var body: some Scene {
        WindowGroup {
            RootView(store: store)
                // The art is what lights the pages, as in the TV app.
                .preferredColorScheme(.dark)
        }
    }
}
