import Alamofire
import Defaults
import Dependencies
import SwiftUI

/// What was asked of the site: its data, a spinner, or what went wrong and what to do about it.
struct LoadedView<Value: Equatable, Content: View>: View {
    let state: DataState<Value>
    let retry: () -> Void
    /// Grey shapes of what's coming; nil: a spinner.
    var placeholder: AnyView?
    @ViewBuilder let content: (Value) -> Content

    var body: some View {
        if let data = state.data {
            content(data)
        } else if let error = state.error {
            ErrorView(message: error.kpMessage, signIn: error.needsSignIn, retry: retry)
        } else {
            Group {
                if let placeholder { placeholder } else { ProgressView() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Something has to hold the focus, or the remote does nothing on this page.
            .focusable()
            .launchFocus(isLast: false)
        }
    }
}

/// A message with what can be done about it, in the middle of whatever room the page gives.
struct CenteredMessage<Actions: View>: View {
    let title: String
    let symbol: String
    var text: String?
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(spacing: 30) {
            Image(systemName: symbol)
                .font(.system(size: 90))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(verbatim: title)
                .font(.title2.bold())
            if let text {
                Text(verbatim: text)
                    .foregroundStyle(.secondary)
            }
            actions
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 1000)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct ErrorView: View {
    let message: String
    /// The site wants a signed-in account: the button opens the sign-in instead of trying again.
    var signIn = false
    let retry: () -> Void

    @Dependency(\.appRouter) private var appRouter
    /// Signed in since the error: trying again is the way on now.
    @Default(.isLoggedIn) private var isLoggedIn
    /// The site refuses everything: one request tells whether it still does, and only then the page tries again.
    @Default(.siteBan) private var siteBan

    private var asksToSignIn: Bool { signIn && !isLoggedIn && siteBan == nil }

    var body: some View {
        CenteredMessage(
            title: siteBan?.text ?? message,
            symbol: asksToSignIn ? "person.crop.circle.badge.exclamationmark" : "wifi.exclamationmark"
        ) {
            if asksToSignIn {
                Button("Войти") { appRouter.present(.signIn) }
                    .launchFocus()
            } else {
                Button("Повторить") {
                    if siteBan == nil { retry() } else { Task { await SiteAccess.retry() } }
                }
                .launchFocus()
            }
        }
        .onChange(of: siteBan == nil) { _, isOpen in
            if isOpen { retry() }
        }
        .onChange(of: isLoggedIn) { _, isLoggedIn in
            if signIn, isLoggedIn { retry() }
        }
    }
}

/// Nothing here.
struct EmptyMessage: View {
    let text: String
    let symbol: String

    var body: some View {
        CenteredMessage(title: text, symbol: symbol) {}
        .focusable()
    }
}

/// In place of the site's sections while the account has no premium, or isn't known to have it yet (see `PremiumRule`).
struct PremiumGateView: View {
    let gate: PremiumGate
    let isChecking: Bool
    /// Why the last check didn't work out: not the same as no premium.
    let error: String?
    let check: () -> Void

    @Dependency(\.appRouter) private var appRouter

    private var title: String {
        if gate == .missing { return "Нужен Premium" }
        return error == nil ? "Проверяем Premium" : "Не удалось проверить Premium"
    }

    private var message: String {
        guard gate == .missing else { return error ?? "Это займёт несколько секунд." }
        let text = "На этом аккаунте нет действующей подписки. Оформите её на сайте с телефона или компьютера и нажмите «Проверить снова»."
        return error.map { "\(text)\nПроверить не удалось: \($0)" } ?? text
    }

    var body: some View {
        CenteredMessage(title: title, symbol: "crown.fill", text: message) {
            Button(isChecking ? "Проверяем…" : "Проверить снова", action: check)
                .disabled(isChecking)
            Button("Выйти из аккаунта") { appRouter.present(.signOut) }
        }
    }
}

/// Over the pages while the site refuses this Apple TV: nothing is asked of it until «Повторить» is pressed on a page.
struct SiteClosedBar: View {
    let ban: SiteBan

    var body: some View {
        Label {
            Text(verbatim: "\(ban.text). КиноЗал к нему не обращается, пока вы не нажмёте «Повторить» в настройках.")
        } icon: {
            Image(systemName: "hand.raised.fill")
        }
        .font(.caption)
        .padding(.horizontal, 30)
        .padding(.vertical, 16)
        .background(.regularMaterial, in: .capsule)
    }
}

extension DataPaginationState {
    /// The next page didn't come because of the connection or the site itself: it may come if asked again. Past the last
    /// page the site answers with an error of its own, and there's nothing more to ask for.
    var isRetryable: Bool {
        guard let error = error?.asAFError else { return false }
        return error.isSessionTaskError || (error.responseCode ?? 0) >= 500
    }
}

/// Under a grid: the next page is on its way, or didn't come and may be asked for again.
struct NextPageFooter: View {
    let pagination: DataPaginationState
    let retry: () -> Void

    var body: some View {
        if pagination == .loading {
            ProgressView().frame(maxWidth: .infinity)
        } else if pagination.isRetryable {
            Button("Загрузить ещё", action: retry)
                .frame(maxWidth: .infinity)
                // The whole width takes the focus coming down from any poster.
                .focusSection()
        }
    }
}

extension View {
    /// The symbols differ in size, the round buttons with them don't.
    func roundIcon() -> some View {
        labelStyle(.iconOnly).frame(width: 40, height: 40)
    }
}
