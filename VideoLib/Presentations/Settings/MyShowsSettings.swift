import Defaults
import SwiftUI

/// MyShows: the scrobble token (kept in the keychain, never shown again) and the two switches.
struct MyShowsSettings: View {
    @Default(.myShowsScrobble) private var scrobble
    @Default(.myShowsMarkButton) private var markButton

    @Binding var hasToken: Bool
    let enterToken: () -> Void

    @State private var isDisconnecting = false

    var body: some View {
        Section {
            if hasToken {
                SwitchRow(title: "Отмечать просмотренное из плеера", isOn: $scrobble)
                SwitchRow(title: "Кнопка «Отметить просмотренным» отмечает и там", isOn: $markButton)
                Button("Отключить MyShows", role: .destructive) { isDisconnecting = true }
                    .confirmationDialog("Отключить MyShows?", isPresented: $isDisconnecting, titleVisibility: .visible) {
                        Button("Отключить", role: .destructive) {
                            MyShowsToken.delete()
                            hasToken = false
                        }
                        Button("Отмена", role: .cancel) {}
                    } message: {
                        Text("Чтобы подключить снова, понадобится токен с сайта MyShows.")
                    }
            } else {
                Button("Ввести токен", action: enterToken)
            }
        } header: {
            Text(verbatim: "MyShows")
        } footer: {
            Text(verbatim: hasToken
                ? "MyShows подключён."
                : "Токен выдаётся на сайте MyShows: «Профиль › История просмотров» (нужна подписка PRO).")
        }
    }
}

/// The token on a page of its own, like the site's address: there the system offers to type on an iPhone. In plain
/// sight, since a long token typed blind can't be checked.
struct MyShowsTokenView: View {
    let saved: () -> Void

    @State private var text = ""
    @State private var isChecking = false
    @State private var status: String?

    var body: some View {
        EntryPage(
            title: "Токен MyShows", symbol: "checkmark.rectangle.stack",
            text: "Его удобно вставить с iPhone: он предложит это сам, когда откроется клавиатура."
        ) {
            TextField("Токен", text: $text)
                .keyboardType(.asciiCapable)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onChange(of: text) { status = nil }
                .onSubmit(save)
            EntryButton(title: "Проверить и сохранить", isWorking: isChecking, action: save)
                .disabled(isChecking || text.trim().isEmpty)
            if let status { EntryProblem(text: status) }
        }
    }

    private func save() {
        let token = text.trim()
        guard !token.isEmpty, !isChecking else { return }
        guard MyShowsToken.isWellFormed(token) else {
            status = "В токене только латиница и цифры. Похоже, вставилось что-то лишнее."
            return
        }
        isChecking = true
        Task {
            switch await MyShowsScrobbler.shared.check(token) {
            case .ok:
                if MyShowsToken.save(token) { saved() } else { status = "Не удалось сохранить токен." }
            case .unauthorized:
                status = "MyShows не принял токен: проверьте его и подписку PRO."
            case let .failed(message):
                status = "Не удалось проверить: \(message)"
            }
            isChecking = false
        }
    }
}
