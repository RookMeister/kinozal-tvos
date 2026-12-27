import Defaults
import SQLiteData
import SwiftUI

/// «История»: what was watched and when, by day, the latest first; a series' episodes of a day are one line.
struct HistoryView: View {
    @FetchAll(Viewing.where { !$0.isDeleted }.order { $0.endedAt.desc() }) private var viewings: [Viewing]
    @FetchAll(PastViewing.all) private var past: [PastViewing]
    @Environment(\.openRoute) private var openRoute

    /// nil until it's put together for the first time.
    @State private var shown: HistoryShown?
    @State private var changes = 0

    var body: some View {
        Group {
            if let shown {
                if shown.days.isEmpty {
                    EmptyMessage(text: "Здесь появится всё, что вы посмотрите", symbol: "clock")
                } else {
                    list(shown)
                }
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .focusable()
            }
        }
        .onChange(of: viewings) { changes += 1 }
        .onChange(of: past) { changes += 1 }
        .task(id: changes) { await load() }
    }

    /// Away from the screen: it may be thousands of lines.
    private func load() async {
        let (viewings, past) = (viewings, past)
        let new = await Task.detached(priority: .userInitiated) {
            let content = HistoryContent(viewings: viewings, past: past)
            return HistoryShown(content.all, content, nil)
        }.value
        guard !Task.isCancelled else { return }
        shown = new
    }

    private func list(_ shown: HistoryShown) -> some View {
        MediaList {
            ForEach(shown.days) { day in
                MediaListHeading(text: ReleaseDay.long(day.id))
                ForEach(shown.entries[day.id] ?? []) { row($0) }
            }
        }
    }

    @ViewBuilder
    private func row(_ entry: HistoryEntry<HistoryLine>) -> some View {
        if let line = entry.items.last {
            MediaRow(title: line.name, detail: entry.isGroup ? entry.text : line.detail, poster: line.poster) {
                if let movie = line.movie { openRoute(.details(movie)) }
            } trailing: {
                Text(verbatim: entry.isGroup ? entry.facts() : line.facts)
            }
        }
    }
}
