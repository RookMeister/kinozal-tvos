import Dependencies
import Defaults
import Kingfisher
import SQLiteData
import SwiftUI

@main
struct VideoLibApp: App {
    @State private var cookiesManager: CookiesManager = .shared

    init() {
        prepareDependencies {
            $0.defaultDatabase = AppDatabase.open()
        }
        @Dependency(\.defaultDatabase) var database
        SiteAccount.start(database)
        Connectivity.shared.start()

        KingfisherManager.shared.defaultOptions += [
            .backgroundDecode,
            // Pictures too, when they are at the site's own address.
            .requestModifier(AnyModifier { SiteAccess.refusal(to: $0.url) == nil ? $0 : nil }),
        ]
        // Less than on a Mac: an Apple TV closes an app that takes too much memory.
        ImageCache.default.memoryStorage.config.totalCostLimit = 150 * 1024 * 1024
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}
