import SwiftUI

/// The first launch: what the app is, and the site's address.
struct OnboardingView: View {
    var body: some View {
        VStack(spacing: 50) {
            VStack(spacing: 20) {
                Image(.kinoZalMark)
                    .resizable()
                    .scaledToFit()
                    .frame(height: 160)
                    .accessibilityHidden(true)
                Text(AppInfo.name)
                    .font(.title.bold())
                Text(AppInfo.summary)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            SiteAddressForm()
                .frame(width: 760)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 1000)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
