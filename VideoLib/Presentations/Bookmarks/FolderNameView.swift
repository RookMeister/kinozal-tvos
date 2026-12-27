import ComposableArchitecture
import SwiftUI

/// The name of a bookmarks folder.
struct FolderNameView: View {
    @Bindable var store: StoreOf<FolderNameFeature>

    var body: some View {
        EntryPage(title: store.folder == nil ? "Новая папка" : "Название папки", symbol: "folder") {
            TextField("Название", text: $store.name)
                .onSubmit { store.send(.submit) }
            EntryButton(title: "Сохранить", isWorking: store.status.isLoading) { store.send(.submit) }
                .disabled(!store.canSubmit || store.status.isLoading)
            if let error = store.status.error { EntryProblem(text: error.kpMessage) }
        }
    }
}
