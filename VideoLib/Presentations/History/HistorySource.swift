import Defaults
import SQLiteData
import SwiftUI

/// Puts the journal together for «История» and «Итоги», and again when it changes.
struct HistorySource<Page: View>: View {
    /// The history, and how many times it was put together.
    @ViewBuilder let page: (HistoryContent, Int) -> Page

    @FetchAll(Viewing.where { !$0.isDeleted }.order { $0.endedAt.desc() }) private var viewings: [Viewing]
    @FetchAll(PastViewing.all) private var past: [PastViewing]
    @Default(.originalNames) private var originals
    @Default(.historyEdits) private var edits

    /// nil until it's put together for the first time.
    @State private var content: HistoryContent?
    @State private var version = 0
    @State private var changes = 0

    var body: some View {
        Group {
            if let content {
                page(content, version)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    // Something has to hold the focus, or the remote does nothing on this page.
                    .focusable()
            }
        }
        .background { journalWatcher }
        .task(id: changes) { await load() }
    }

    // Apart from the page: one long chain takes the compiler seconds.
    private var journalWatcher: some View {
        Color.clear
            .onChange(of: viewings) { changes += 1 }
            .onChange(of: past) { changes += 1 }
            .onChange(of: originals) { changes += 1 }
            .onChange(of: edits) { changes += 1 }
    }

    /// Away from the screen: it may be thousands of lines.
    private func load() async {
        // Several changes at once are one.
        if content != nil { try? await Task.sleep(for: .milliseconds(200)) }
        guard !Task.isCancelled else { return }
        let (viewings, past) = (viewings, past)
        let new = await Task.detached(priority: .userInitiated) { HistoryContent(viewings: viewings, past: past) }.value
        guard !Task.isCancelled else { return }
        content = new
        version += 1
    }
}
