import ComposableArchitecture
import SwiftUI

/// The name of a bookmarks folder.
struct FolderNameView: View {
    @Bindable var store: StoreOf<FolderNameFeature>

    var body: some View {
        VStack(spacing: 40) {
            Text(verbatim: store.folder == nil ? "Новая папка" : "Название папки")
                .font(.title2.bold())
            TextField("Название", text: $store.name)
                .onSubmit { store.send(.submit) }
            Button {
                store.send(.submit)
            } label: {
                if store.status.isLoading { ProgressView() } else { Text("Сохранить") }
            }
            .disabled(!store.canSubmit || store.status.isLoading)
            if let error = store.status.error {
                Text(verbatim: error.kpMessage)
                    .foregroundStyle(.red)
            }
        }
        .frame(maxWidth: 900)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
    }
}
