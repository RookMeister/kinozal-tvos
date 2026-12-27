import Defaults
import SwiftUI

/// MyShows: the scrobble token (kept in the keychain, never shown again) and the two switches.
struct MyShowsSettings: View {
    @Default(.myShowsScrobble) private var scrobble
    @Default(.myShowsMarkButton) private var markButton

    @State private var hasToken = MyShowsToken.isSet
    @State private var text = ""
    @State private var isChecking = false
    @State private var status: String?

    var body: some View {
        Section {
            if hasToken {
                Toggle("Отмечать просмотренное из плеера", isOn: $scrobble)
                Toggle("Кнопка «Отметить просмотренным» отмечает и там", isOn: $markButton)
                Button("Отключить MyShows", role: .destructive) {
                    MyShowsToken.delete()
                    hasToken = false
                    status = nil
                }
            } else {
                SecureField("Токен MyShows", text: $text)
                    .onSubmit(save)
                Button(isChecking ? "Проверяем…" : "Сохранить токен", action: save)
                    .disabled(isChecking || text.trim().isEmpty)
            }
        } header: {
            Text(verbatim: "MyShows")
        } footer: {
            Text(verbatim: status ?? "Токен выдаётся на сайте MyShows: «Профиль › История просмотров» (нужна подписка PRO). Его удобно вставить с iPhone, когда откроется клавиатура.")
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
                hasToken = MyShowsToken.save(token)
                status = hasToken ? "MyShows принял токен." : "Не удалось сохранить токен."
                if hasToken { text = "" }
            case .unauthorized:
                status = "MyShows не принял токен: проверьте его и подписку PRO."
            case let .failed(message):
                status = "Не удалось проверить: \(message)"
            }
            isChecking = false
        }
    }
}
