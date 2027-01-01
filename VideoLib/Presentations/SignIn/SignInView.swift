import ComposableArchitecture
import SwiftUI

/// The site's account. The remote's keyboard can also be typed on from an iPhone nearby.
struct SignInView: View {
    @Bindable var store: StoreOf<SignInFeature>

    private enum Field { case username, password }

    @FocusState private var focus: Field?

    var body: some View {
        EntryPage(
            title: "Вход в аккаунт", symbol: "person.crop.circle",
            text: "Логин и пароль от сайта. Их удобно набрать на iPhone: он предложит это сам, когда откроется клавиатура."
        ) {
            TextField("Почта или логин", text: $store.username)
                .textContentType(.username)
                .keyboardType(.emailAddress)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .focused($focus, equals: .username)
                .onSubmit { focus = .password }
            SecureField("Пароль", text: $store.password)
                .textContentType(.password)
                .focused($focus, equals: .password)
            EntryButton(title: "Войти", isWorking: store.status.isLoading) { store.send(.submit) }
                .disabled(!store.canSubmit || store.status.isLoading)
            if let error = store.status.error { EntryProblem(text: error.kpMessage) }
        }
    }
}
