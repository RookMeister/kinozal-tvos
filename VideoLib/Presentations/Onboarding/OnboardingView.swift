import SwiftUI

/// The first launch: what the app is, and the site's address.
struct OnboardingView: View {
    var body: some View {
        VStack(spacing: 40) {
            Image(.kinoZalMark)
                .resizable()
                .scaledToFit()
                .frame(height: 160)
                .accessibilityHidden(true)
            Text(AppInfo.name)
                .font(.largeTitle.bold())
            Text(AppInfo.summary)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            SiteAddressForm()
        }
        .frame(maxWidth: 1000)
    }
}
