import Defaults
import Dependencies
import SwiftUI

struct SettingsView: View {
    @Default(.isLoggedIn) private var isLoggedIn
    @Default(.isUserPremium) private var premiumDays
    @Default(.siteProfile) private var profile
    @Default(.siteProfileCheckedAt) private var profileCheckedAt
    @Default(.siteBan) private var siteBan
    @Default(.defaultQuality) private var quality
    @Default(.autoNextEpisode) private var autoNextEpisode

    @Dependency(\.appRouter) private var appRouter
    @Dependency(\.accountRepository) private var accountRepository
    @State private var isRetrying = false
    @State private var isAddressShown = false
    @State private var isTokenShown = false
    @State private var hasToken = MyShowsToken.isSet

    var body: some View {
        HStack(alignment: .top, spacing: 100) {
            about
            Form {
                if let siteBan {
                    Section("Сайт") {
                        Text(verbatim: siteBan.text)
                        Button(isRetrying ? "Проверяем…" : "Повторить", action: retry)
                            .disabled(isRetrying)
                    }
                }

                Section("Аккаунт") {
                    if isLoggedIn {
                        LabeledContent(profile?.nickname ?? "Вы вошли", value: premiumDays.map { "Premium: \($0.counted("день", "дня", "дней"))" } ?? "Без Premium")
                            .focusable()
                    } else {
                        Button("Войти") { appRouter.present(.signIn) }
                    }
                    Button("Адрес сайта") { isAddressShown = true }
                    if isLoggedIn {
                        Button("Выйти", role: .destructive) { appRouter.present(.signOut) }
                    }
                }

                Section("Просмотр") {
                    Picker("Качество", selection: $quality) {
                        ForEach(DefaultQuality.allCases.filter { $0 != .ask }) { Text($0.localizedKey).tag($0) }
                    }
                    // A form's own style opens the choices as a page, on a stack that takes only the app's pages.
                    .pickerStyle(.menu)
                    Toggle("Включать следующую серию", isOn: $autoNextEpisode)
                }

                MyShowsSettings(hasToken: $hasToken) { isTokenShown = true }
            }
            .scrollClipDisabled()
            .frame(width: 960)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .fullScreenCover(isPresented: $isAddressShown) {
            EntryPage(title: "Адрес сайта", symbol: "globe") { SiteAddressForm() }
        }
        .fullScreenCover(isPresented: $isTokenShown) {
            MyShowsTokenView {
                hasToken = true
                isTokenShown = false
            }
        }
        // Each account has its own token.
        .onChange(of: isLoggedIn) { hasToken = MyShowsToken.isSet }
        .task(id: isLoggedIn) { await readProfile() }
    }

    /// At the left, as in the Apple TV's own settings: whose they are.
    private var about: some View {
        VStack(spacing: 16) {
            Image(.kinoZalMark)
                .resizable()
                .scaledToFit()
                .frame(height: 220)
                .padding(.bottom, 20)
                .accessibilityHidden(true)
            Text(verbatim: AppInfo.name)
                .font(.title3.bold())
            Text(verbatim: AppInfo.versionLine)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(verbatim: AppInfo.upstreamCredit)
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .multilineTextAlignment(.center)
        .frame(width: 560)
        .frame(maxHeight: .infinity)
    }

    private func retry() {
        isRetrying = true
        Task {
            _ = await SiteAccess.retry()
            isRetrying = false
        }
    }

    /// Who's signed in, once a day.
    private func readProfile() async {
        guard isLoggedIn, profile == nil || Date.now.timeIntervalSince(profileCheckedAt) > 24 * 3600 else { return }
        guard let new = try? await accountRepository.getProfile(), Defaults[.isLoggedIn] else { return }
        profile = new
        profileCheckedAt = .now
    }
}
