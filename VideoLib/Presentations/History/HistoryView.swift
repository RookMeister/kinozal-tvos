import Defaults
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

/// «История»: what was watched and when, by day, the latest first; a series' episodes of a day are one line, which
/// opens into them. Holding a line down offers to open the title's page, change the date or delete it.
struct HistoryView: View {
    var body: some View {
        HistorySource { HistoryList(content: $0, version: $1) }
    }
}

private struct HistoryList: View {
    let content: HistoryContent
    /// How many times it was put together.
    let version: Int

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

    @Default(.historyAccount) private var account
    @Environment(\.openRoute) private var openRoute

    @State private var filter = Filter.all
    /// nil until it's put together for the first time.
    @State private var shown: HistoryShown?
    @State private var asked: Ask?
    /// How many rows are on the page: at each press the remote's focus is looked for among all of them, and with the
    /// whole history there that takes seconds.
    @State private var limit = Self.portion

    private static let portion = 60
    @State private var redated: HistoryChosen?
    @State private var deleted: HistoryChosen?
    @Bindable private var list = HistoryListState.shared

    var body: some View {
        Group {
            if let shown {
                if content.all.isEmpty {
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
        .onChange(of: account, initial: true) { list.use(account) }
        .task(id: Ask(filter: filter, query: list.query, version: version)) { await show() }
        .fullScreenCover(item: $redated) { HistoryDatePage(chosen: $0) }
        .confirmationDialog("Удалить из «Истории»?", isPresented: isDeleting, titleVisibility: .visible, presenting: deleted) { chosen in
            Button(chosen.lines.count > 1 ? "Удалить: \(chosen.lines.count)" : "Удалить", role: .destructive) { delete(chosen) }
            Button("Отмена", role: .cancel) {}
        } message: { chosen in
            Text(verbatim: "\(chosen.fullName)\n\n\(chosen.lines.count == 1 ? "Запись пропадёт" : "Записи этого дня пропадут") из «Истории» и «Итогов». Галочки и место просмотра останутся, на сайте и в MyShows ничего не изменится.")
        }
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

    private func show() async {
        let content = content
        let ask = Ask(filter: filter, query: list.query, version: version)
        // While it's typed.
        if let asked, asked.query != ask.query, !ask.query.isEmpty { try? await Task.sleep(for: .milliseconds(150)) }
        guard !Task.isCancelled else { return }
        let new = await Task.detached(priority: .userInitiated) { HistoryShown(ask.filter.lines(content), content, HistorySearch(ask.query)) }.value
        guard !Task.isCancelled else { return }
        let isNarrowed = ask.filter != .all || new.isSearch
        // Another filter or search: what's found is in sight.
        if asked?.filter != ask.filter || asked?.query != ask.query || list.folds.isNarrowed != isNarrowed {
            list.folds.narrow(isNarrowed)
            limit = Self.portion
        }
        (shown, asked) = (new, ask)
    }

    // MARK: The page

    private func page(_ content: HistoryContent, _ shown: HistoryShown) -> some View {
        MediaList {
            HStack(spacing: 30) {
                Picker("Что", selection: $filter) {
                    // Nothing of a kind: nothing is said of it.
                    ForEach(Filter.allCases.filter { $0 == filter || $0.count(content.counts) > 0 }) {
                        Text(verbatim: "\($0.title) · \($0.count(content.counts).grouped)").tag($0)
                    }
                }
                TextField("Поиск в истории", text: $list.query)
                    .autocorrectionDisabled()
            }
            .pickerStyle(.menu)
            .focusSection()
            Text("Чтобы изменить дату или удалить запись, удерживайте её")
                .font(.caption)
                .foregroundStyle(.secondary)

            days(shown)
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
        let rows = self.rows(shown)
        let last = Set(rows.suffix(20).map(\.id))
        ForEach(rows) { row in
            // One view for each row, so the rest needn't be made to count them.
            VStack(alignment: .leading) { view(row, shown) }
                .onAppear { if last.contains(row.id) { more(rows) } }
        }
        // Still in sight with no row to come: days were folded, say.
        Color.clear
            .frame(height: 1)
            .id(limit)
            .onAppear { more(rows) }
    }

    private func more(_ rows: [Row]) {
        if rows.count >= limit { limit = rows.count + Self.portion }
    }

    /// A day's heading, an entry of it, an episode of an opened one.
    private enum Row: Identifiable {
        case day(HistoryDay<HistoryLine>)
        case entry(HistoryEntry<HistoryLine>)
        case episode(HistoryLine, of: String)

        var id: String {
            switch self {
            case let .day(day): "day|\(day.id.timeIntervalSince1970)"
            case let .entry(entry): "entry|\(entry.id)"
            case let .episode(line, entry): "episode|\(entry)|\(line.id)"
            }
        }
    }

    private func rows(_ shown: HistoryShown) -> [Row] {
        var rows: [Row] = []
        for day in shown.days where rows.count < limit {
            rows.append(.day(day))
            guard list.folds.isOpen(day.id) else { continue }
            // Within a day too: what the site had marked may all be of one.
            for entry in shown.entries[day.id] ?? [] where rows.count < limit {
                rows.append(.entry(entry))
                if isOpen(entry, shown) { rows += entry.items.map { .episode($0, of: entry.id) } }
            }
        }
        return rows
    }

    private func isOpen(_ entry: HistoryEntry<HistoryLine>, _ shown: HistoryShown) -> Bool {
        entry.isGroup && list.opened.contains(entry.id) != shown.opened.contains(entry.id)
    }

    @ViewBuilder
    private func view(_ row: Row, _ shown: HistoryShown) -> some View {
        switch row {
        case let .day(day): heading(day)
        case let .entry(entry): self.entry(entry, isOpen: isOpen(entry, shown))
        case let .episode(line, _): episode(line)
        }
    }

    private func heading(_ day: HistoryDay<HistoryLine>) -> some View {
        let isOpen = list.folds.isOpen(day.id)
        return Button {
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
    }

    private func title(_ day: Date) -> String {
        let text = ReleaseDay.past(day, now: .now)
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    @ViewBuilder
    private func entry(_ entry: HistoryEntry<HistoryLine>, isOpen: Bool) -> some View {
        if let line = entry.items.last {
            MediaRow(title: line.name, detail: entry.isGroup ? entry.text : line.detail, poster: line.poster) {
                if entry.isGroup { toggle(entry) } else if let movie = line.movie { openRoute(.details(movie)) }
            } trailing: {
                Text(verbatim: entry.isGroup ? entry.facts() : line.facts)
                if entry.isGroup {
                    Image(systemName: "chevron.down")
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                        .accessibilityHidden(true)
                }
            }
            .accessibilityValue(entry.isGroup ? isOpen ? "Раскрыто" : "Свёрнуто" : "")
            .contextMenu {
                if entry.isGroup, let movie = line.movie {
                    Button("Открыть страницу сериала") { openRoute(.details(movie)) }
                }
                actions(entry.items)
            }
        }
    }

    private func episode(_ line: HistoryLine) -> some View {
        Button {
            if let movie = line.movie { openRoute(.details(movie)) }
        } label: {
            HStack {
                Text(verbatim: line.detail)
                Spacer(minLength: 40)
                Text(verbatim: line.facts)
                    .foregroundStyle(.secondary)
            }
            .font(.caption)
            .lineLimit(1)
        }
        .buttonStyle(EpisodeButtonStyle())
        .contextMenu { actions([line]) }
        // Its words stand under the series' name, and the lines closer than those of the list.
        .padding(.leading, 108)
        .padding(.top, -14)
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

/// An episode under its series: a plain line until the remote is on it, so that many fit the screen.
private struct EpisodeButtonStyle: ButtonStyle {
    func makeBody(configuration: ButtonStyleConfiguration) -> some View { Line(configuration: configuration) }

    private struct Line: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isFocused) private var isFocused

        var body: some View {
            configuration.label
                .padding(.horizontal, 28)
                .padding(.vertical, 14)
                .background(.white.opacity(isFocused ? 0.2 : 0), in: .rect(cornerRadius: 14))
                .scaleEffect(configuration.isPressed ? 0.98 : 1)
                .animation(.easeOut(duration: 0.15), value: isFocused)
        }
    }
}
