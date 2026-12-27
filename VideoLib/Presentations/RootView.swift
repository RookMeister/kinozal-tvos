import Defaults
import SwiftUI

/// The first launch asks for the site's address; after that, the app's sections in the bar at the top.
struct RootView: View {
    @Default(.mirror) private var mirror

    var body: some View {
        if SiteAddress.isConfigured(mirror) {
            TabView {
                Tab(Tabs.home.title, systemImage: Tabs.home.image) {
                    HomeView()
                        // Another address: its own titles.
                        .id(mirror)
                }
                Tab("Настройки", systemImage: "gearshape") {
                    SettingsView()
                }
            }
        } else {
            OnboardingView()
        }
    }
}
