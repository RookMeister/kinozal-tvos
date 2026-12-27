import Defaults
import SQLiteData
import SwiftUI

/// The lines an action is about: one, or a series' of a day.
struct HistoryChosen: Identifiable {
    let lines: [HistoryLine]
    var id: String { lines.map(\.id).joined(separator: ",") }

    /// «Name · 1 сезон, 5 серия», «Name · 1 сезон, серии 1–5».
    var fullName: String {
        guard lines.count > 1, let first = lines.first else { return lines.first?.fullName ?? "" }
        return "\(first.name) · \(HistoryText.episodes(lines.map { ($0.season, $0.episode) }))"
    }
}

/// «История»: what was watched and when, by day, the latest first; a series' episodes of a day are one line. Holding a line
/// down offers to show its episodes, change the date or delete it. And «Итоги», what it adds up to.
struct HistoryView: View {
    private enum Part { case viewings, recap }

    /// What the list is put together for.
    private struct Ask: Equatable {
        let filter: Filter
        let query: String
        let version: Int
    }

    private enum Filter: CaseIterable, Identifiable {
        case all, series, films

        var id: Self { self }

        var title: String {
            switch self {
            case .all: "Все"
            case .series: "Сериалы"
            case .films: "Фильмы"
            }
        }

        func lines(_ content: HistoryContent) -> [HistoryLine] {
            self == .all ? content.all : content.all.filter { $0.isSeries == (self == .series) }
        }

        /// Titles, not episodes.
        func count(_ counts: HistoryCounts) -> Int {
            switch self {
            case .all: counts.titles
            case .series: counts.series
            case .films: counts.films
            }
        }
    }

    @FetchAll(Viewing.where { !$0.isDeleted }.order { $0.endedAt.desc() }) private var viewings: [Viewing]
    @FetchAll(PastViewing.all) private var past: [PastViewing]
    @Default(.originalNames) private var originals
    @Default(.historyEdits) private var edits
    @Default(.historyAccount) private var account
    @Environment(\.openRoute) private var openRoute

    @State private var part = Part.viewings
    @State private var filter = Filter.all
    /// nil until it's put together for the first time.
    @State private var content: HistoryContent?
    /// How many times it was.
    @State private var version = 0
    @State private var shown: HistoryShown?
    @State private var asked: Ask?
    @State private var changes = 0
    @State private var redated: HistoryChosen?
    @State private var deleted: HistoryChosen?
    @Bindable private var list = HistoryListState.shared

    var body: some View {
        Group {
            if let content, let shown {
                if content.all.isEmpty, !content.hasPast {
                    EmptyMessage(text: "Здесь появится всё, что вы посмотрите", symbol: "clock")
                } else {
                    page(content, shown)
                }
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .focusable()
            }
        }
        .background { journalWatcher }
        .onChange(of: account, initial: true) { list.use(account) }
        .task(id: Ask(filter: filter, query: list.query, version: version)) { await show() }
        .task(id: changes) { await load() }
        .fullScreenCover(item: $redated) { HistoryDatePage(chosen: $0) }
        .confirmationDialog("Удалить из «Истории»?", isPresented: isDeleting, titleVisibility: .visible, presenting: deleted) { chosen in
            Button(chosen.lines.count > 1 ? "Удалить: \(chosen.lines.count)" : "Удалить", role: .destructive) { delete(chosen) }
            Button("Отмена", role: .cancel) {}
        } message: { chosen in
            Text(verbatim: "\(chosen.fullName)\n\n\(chosen.lines.count == 1 ? "Запись пропадёт" : "Записи этого дня пропадут") из «Истории» и «Итогов». Галочки и место просмотра останутся, на сайте и в MyShows ничего не изменится.")
        }
    }

    // Apart from the page: one long chain takes the compiler seconds.
    private var journalWatcher: some View {
        Color.clear
            .onChange(of: viewings) { changes += 1 }
            .onChange(of: past) { changes += 1 }
            .onChange(of: originals) { changes += 1 }
            .onChange(of: edits) { changes += 1 }
    }

    private var isDeleting: Binding<Bool> {
        Binding { deleted != nil } set: { if !$0 { deleted = nil } }
    }

    private func delete(_ chosen: HistoryChosen) {
        var edits = Defaults[.historyEdits]
        for line in chosen.lines { edits[line.key] = HistoryEdit.deleted(now: .now) }
        Defaults[.historyEdits] = edits
    }

    // MARK: Putting it together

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

    private func show() async {
        guard let content else { return }
        let ask = Ask(filter: filter, query: list.query, version: version)
        // While it's typed.
        if let asked, asked.query != ask.query, !ask.query.isEmpty { try? await Task.sleep(for: .milliseconds(150)) }
        guard !Task.isCancelled else { return }
        let new = await Task.detached(priority: .userInitiated) { HistoryShown(ask.filter.lines(content), content, HistorySearch(ask.query)) }.value
        guard !Task.isCancelled else { return }
        let isNarrowed = ask.filter != .all || new.isSearch
        // Another filter or search: what's found is in sight.
        if asked?.filter != ask.filter || asked?.query != ask.query || list.folds.isNarrowed != isNarrowed { list.folds.narrow(isNarrowed) }
        (shown, asked) = (new, ask)
    }

    // MARK: The page

    private func page(_ content: HistoryContent, _ shown: HistoryShown) -> some View {
        MediaList {
            HStack(spacing: 30) {
                Picker("Раздел", selection: $part) {
                    Text("Просмотры").tag(Part.viewings)
                    Text("Итоги").tag(Part.recap)
                }
                if part == .viewings {
                    Picker("Что", selection: $filter) {
                        // Nothing of a kind: nothing is said of it.
                        ForEach(Filter.allCases.filter { $0 == filter || $0.count(content.counts) > 0 }) {
                            Text(verbatim: "\($0.title) · \($0.count(content.counts).grouped)").tag($0)
                        }
                    }
                    TextField("Поиск в истории", text: $list.query)
                        .autocorrectionDisabled()
                }
            }
            .pickerStyle(.menu)
            .focusSection()

            if part == .recap {
                RecapView(content: content)
            } else {
                days(shown)
            }
        }
    }

    @ViewBuilder
    private func days(_ shown: HistoryShown) -> some View {
        if shown.isSearch {
            HStack(spacing: 30) {
                Text(verbatim: shown.counts.foundText ?? "Ничего не нашлось")
                    .foregroundStyle(.secondary)
                Button("Сбросить поиск") { list.query = "" }
            }
            .font(.callout)
            .padding(.top, 20)
        }
        ForEach(shown.days) { day in
            let isOpen = list.folds.isOpen(day.id)
            Button {
                withAnimation { list.folds.toggle(day.id) }
            } label: {
                HStack(spacing: 16) {
                    Text(verbatim: title(day.id))
                    Text(verbatim: day.items.count.grouped)
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.down")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isOpen ? 0 : -90))
                }
                .font(.headline)
            }
            .buttonStyle(HeadingButtonStyle())
            .accessibilityValue(isOpen ? "Раскрыто" : "Свёрнуто")
            .padding(.top, 30)
            if isOpen {
                ForEach(shown.entries[day.id] ?? []) { entry($0, shown) }
            }
        }
    }

    private func title(_ day: Date) -> String {
        let text = ReleaseDay.past(day, now: .now)
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    @ViewBuilder
    private func entry(_ entry: HistoryEntry<HistoryLine>, _ shown: HistoryShown) -> some View {
        if let line = entry.items.last {
            let isOpen = entry.isGroup && list.opened.contains(entry.id) != shown.opened.contains(entry.id)
            MediaRow(title: line.name, detail: entry.isGroup ? entry.text : line.detail, poster: line.poster) {
                // With no page on the site a series still has its episodes to show.
                if let movie = line.movie { openRoute(.details(movie)) } else if entry.isGroup { toggle(entry) }
            } trailing: {
                Text(verbatim: entry.isGroup ? entry.facts() : line.facts)
            }
            .contextMenu {
                if entry.isGroup {
                    Button(isOpen ? "Скрыть серии" : "Показать серии") { toggle(entry) }
                }
                actions(entry.items)
            }
            if isOpen {
                ForEach(entry.items) { line in
                    MediaRow(title: line.detail, detail: "") {
                        if let movie = line.movie { openRoute(.details(movie)) }
                    } trailing: {
                        Text(verbatim: line.facts)
                    }
                    .contextMenu { actions([line]) }
                    .padding(.leading, 108)
                }
            }
        }
    }

    private func toggle(_ entry: HistoryEntry<HistoryLine>) {
        withAnimation { list.opened.formSymmetricDifference([entry.id]) }
    }

    @ViewBuilder
    private func actions(_ lines: [HistoryLine]) -> some View {
        let isOne = lines.count == 1
        Button(isOne ? "Изменить дату" : "Изменить дату всех серий за день") { redated = HistoryChosen(lines: lines) }
        Button(isOne ? "Удалить из «Истории»" : "Удалить серии за день из «Истории»", role: .destructive) { deleted = HistoryChosen(lines: lines) }
    }
}

/// A heading that can be pressed: plain until the remote is on it.
private struct HeadingButtonStyle: ButtonStyle {
    // By its full name: the database library has a `Configuration` too.
    func makeBody(configuration: ButtonStyleConfiguration) -> some View { Heading(configuration: configuration) }

    private struct Heading: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isFocused) private var isFocused

        var body: some View {
            configuration.label
                .padding(.horizontal, 28)
                .padding(.vertical, 12)
                .background(.white.opacity(isFocused ? 0.2 : 0), in: .capsule)
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(.easeOut(duration: 0.15), value: isFocused)
                // The words stand where the lines under them do.
                .padding(.leading, -28)
        }
    }
}
