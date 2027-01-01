import SwiftUI

/// After «Убрать из списка», over the page's bottom for a few seconds: what went, and «Отменить», in focus at once.
struct RemovalBar: View {
    let name: String
    let undo: () -> Void
    /// «Назад» on the remote: taken off for good.
    let close: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 30) {
            Text(verbatim: "«\(name)» больше не в списке")
                .font(.callout)
                .lineLimit(1)
                .truncationMode(.middle)
            Button("Отменить", action: undo)
                .focused($isFocused)
        }
        .padding(.horizontal, 40)
        .padding(.vertical, 24)
        .background(.regularMaterial, in: .rect(cornerRadius: 30))
        .frame(maxWidth: 1200)
        .focusSection()
        .onExitCommand(perform: close)
        .task {
            // The menu it was chosen in gives the focus back to the card first.
            try? await Task.sleep(for: .milliseconds(500))
            isFocused = true
        }
    }
}
