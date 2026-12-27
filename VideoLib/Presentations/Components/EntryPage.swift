import SwiftUI

/// A page that asks for something: a symbol, what it is, the fields and the button, in one narrow column.
struct EntryPage<Fields: View>: View {
    let title: String
    let symbol: String
    var text: String?
    @ViewBuilder let fields: Fields

    var body: some View {
        VStack(spacing: 50) {
            VStack(spacing: 20) {
                Image(systemName: symbol)
                    .font(.system(size: 80))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Color(.accent))
                    .accessibilityHidden(true)
                Text(verbatim: title)
                    .font(.title2.bold())
                if let text {
                    Text(verbatim: text)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            VStack(spacing: 30) { fields }
                .frame(width: 760)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 1000)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .coverBackground()
    }
}

extension View {
    /// Behind a page that covers another: tvOS leaves such a page see-through.
    func coverBackground() -> some View {
        background { Color(white: 0.11).ignoresSafeArea() }
    }
}

/// The page's main button, as wide as its fields; a spinner while it works.
struct EntryButton: View {
    let title: String
    let isWorking: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if isWorking { ProgressView() } else { Text(verbatim: title).bold() }
            }
            .frame(maxWidth: .infinity)
        }
    }
}

/// What went wrong, under the button.
struct EntryProblem: View {
    let text: String

    var body: some View {
        Label {
            Text(verbatim: text)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
        }
        .font(.callout)
        .foregroundStyle(.red)
        // All of it: it says what to do.
        .fixedSize(horizontal: false, vertical: true)
    }
}
