import SwiftUI

struct SettingsView: View {
    var body: some View {
        VStack(spacing: 60) {
            SiteAddressForm()
            VStack(spacing: 10) {
                Text("\(AppInfo.name) · \(AppInfo.versionLine)")
                Text(AppInfo.upstreamCredit)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: 1000)
    }
}
