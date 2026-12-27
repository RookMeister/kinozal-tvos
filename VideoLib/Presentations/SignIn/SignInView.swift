import ComposableArchitecture
import SwiftUI

/// The site's account. The remote's keyboard can also be typed on from an iPhone nearby.
struct SignInView: View {
    @Bindable var store: StoreOf<SignInFeature>

    private enum Field { case username, password }

    @FocusState private var focus: Field?

    var body: some View {
        VStack(spacing: 40) {
            Text("Вход в аккаунт")
                .font(.title.bold())
            Text("Логин и пароль от сайта. Их удобно набрать на iPhone: он предложит это сам, когда откроется клавиатура.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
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
            Button {
                store.send(.submit)
            } label: {
                if store.status.isLoading { ProgressView() } else { Text("Войти") }
            }
            .disabled(!store.canSubmit || store.status.isLoading)
            if let error = store.status.error {
                Text(verbatim: error.kpMessage)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: 1000)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
    }
}
