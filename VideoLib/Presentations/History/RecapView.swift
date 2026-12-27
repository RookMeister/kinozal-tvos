import Charts
import Defaults
import SwiftUI

private extension Date {
    func russian(_ style: Date.FormatStyle) -> String { formatted(style.locale(Locale(identifier: "ru"))) }
}

/// «Итоги»: how much was watched over a month, a year or all the time, when, in which genres and
/// voice-overs, and what most of all.
struct RecapView: View {
    var body: some View {
        HistorySource { content, _ in
            MediaList { RecapContent(content: content) }
        }
    }
}

private struct RecapContent: View {
    let content: HistoryContent

    @Default(.titleGenres) private var genres
    @Environment(\.openRoute) private var openRoute
    @State private var span = Recap.Span.month
    /// A day of the period on screen.
    @State private var day = Date.now

    var body: some View {
        let now = Date.now
        let plays = content.plays
        let first = plays.first?.end ?? now
        let period = Recap.period(span, around: day, first: first, now: now)
        let shown = plays.filter { $0.end >= period.start && $0.end < period.end }
        let bar = Recap.bar(span, period)
        let recap = Recap(shown, bar: bar)
        let onSite = recap.titles.map(\.name).filter { content.titles[$0]?.movie != nil }

        VStack(alignment: .leading, spacing: 30) {
            if plays.isEmpty {
                message("Здесь появятся итоги, когда вы что-нибудь посмотрите или отметите в КиноЗале")
            } else {
                periods(first: first, now: now)
                if shown.isEmpty {
                    message(span == .year ? "В этом году вы ничего не смотрели" : "В этом месяце вы ничего не смотрели")
                } else {
                    tiles(recap, days: Set(shown.map { Calendar.current.startOfDay(for: $0.end) }).count)
                    RecapChart(span: span, unit: bar, period: period, bars: recap.bars)
                    if span != .month {
                        RecapCalendar(period: calendarPeriod(period), bars: Recap(shown, bar: .day).bars)
                    }
                    shares(recap)
                    mostWatched(recap)
                }
            }
        }
        .task(id: onSite) { TitleGenres.recall(onSite) }
    }

    private func message(_ text: String) -> some View {
        VStack(spacing: 30) {
            Image(systemName: "chart.bar")
                .font(.system(size: 90))
                .accessibilityHidden(true)
            Text(verbatim: text)
                .font(.headline)
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, minHeight: 500)
    }

    // MARK: The period

    private func periods(first: Date, now: Date) -> some View {
        HStack(spacing: 30) {
            Picker("Период", selection: $span) {
                Text("Месяц").tag(Recap.Span.month)
                Text("Год").tag(Recap.Span.year)
                Text("Всё время").tag(Recap.Span.all)
            }
            .pickerStyle(.menu)
            if span != .all {
                let calendar = Calendar.current
                arrow("chevron.left", "Раньше", isOn: calendar.compare(day, to: first, toGranularity: span.unit) == .orderedDescending) {
                    day = Recap.step(span, from: day, by: -1, first: first, now: now)
                }
                Text(verbatim: periodTitle)
                    .font(.headline)
                    .frame(minWidth: 300)
                arrow("chevron.right", "Позже", isOn: calendar.compare(day, to: now, toGranularity: span.unit) == .orderedAscending) {
                    day = Recap.step(span, from: day, by: 1, first: first, now: now)
                }
            }
        }
        .focusSection()
    }

    private func arrow(_ symbol: String, _ name: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol) }
            .disabled(!isOn)
            .accessibilityLabel(name)
    }

    /// «Декабрь 2026», «2026».
    private var periodTitle: String {
        span == .month ? MonthGrid(of: day).title() : "\(Calendar.current.component(.year, from: day))"
    }

    /// The last year of all the time: more doesn't fit in a row.
    private func calendarPeriod(_ period: DateInterval) -> DateInterval {
        guard let yearBefore = Calendar.current.date(byAdding: .year, value: -1, to: period.end) else { return period }
        return DateInterval(start: max(period.start, yearBefore), end: period.end)
    }

    // MARK: What it adds up to

    private func tiles(_ recap: Recap, days: Int) -> some View {
        HStack(spacing: 24) {
            tile("clock", "Посмотрено", Recap.time(recap.seconds))
            tile("film", "Фильмов", recap.films.grouped)
            tile("tv", "Сериалов", recap.series.grouped, detail: recap.episodes > 0 ? recap.episodes.counted("серия", "серии", "серий") : nil)
            tile("calendar", "Дней с просмотром", "\(days)")
        }
    }

    private func tile(_ symbol: String, _ title: String, _ value: String, detail: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label {
                Text(verbatim: title).foregroundStyle(.secondary)
            } icon: {
                Image(systemName: symbol).foregroundStyle(Color(.accent))
            }
            .font(.caption)
            Text(verbatim: value)
                .font(.title3.bold().monospacedDigit())
            // Kept empty where there's nothing to say, so that the tiles are of one height.
            Text(verbatim: detail ?? " ")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .recapPanel()
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func shares(_ recap: Recap) -> some View {
        let genres = Recap.genres(recap.titles, of: genres)
        if !genres.isEmpty || !recap.voices.isEmpty {
            HStack(alignment: .top, spacing: 24) {
                if !genres.isEmpty { RecapShares(title: "Любимые жанры", shares: genres) }
                if !recap.voices.isEmpty { RecapShares(title: "Любимые озвучки", shares: recap.voices) }
            }
            .focusSection()
        }
    }

    @ViewBuilder
    private func mostWatched(_ recap: Recap) -> some View {
        MediaListHeading(text: "Больше всего смотрели")
        ForEach(recap.titles.prefix(5)) { title in
            if let known = content.titles[title.name] {
                MediaRow(title: known.name, detail: known.isSeries ? "Сериал" : "Фильм", poster: known.poster) {
                    if let movie = known.movie { openRoute(.details(movie)) }
                } trailing: {
                    Text(verbatim: Recap.time(title.seconds))
                }
            }
        }
    }
}

// MARK: - Panels

private struct RecapPanel: ViewModifier {
    /// Nothing in it can be pressed, but the page scrolls only to where the remote can go.
    let isStop: Bool
    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        content
            .padding(28)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(isFocused ? 0.16 : 0.08), in: .rect(cornerRadius: 20))
            .focusable(isStop)
            .focused($isFocused)
            .animation(.easeOut(duration: 0.15), value: isFocused)
    }
}

private extension View {
    func recapPanel(isStop: Bool = false) -> some View { modifier(RecapPanel(isStop: isStop)) }
}

/// Genres or voice-overs: each one's part, the biggest first.
private struct RecapShares: View {
    let title: String
    let shares: [Recap.Share]

    var body: some View {
        let total = shares.reduce(0) { $0 + $1.seconds }
        let most = shares.first?.seconds ?? 0
        VStack(alignment: .leading, spacing: 20) {
            Text(verbatim: title)
                .font(.headline)
            ForEach(shares.prefix(6)) { share in
                VStack(spacing: 10) {
                    HStack {
                        Text(verbatim: share.name)
                            .lineLimit(1)
                        Spacer(minLength: 16)
                        Text(verbatim: total > 0 ? "\(Int((share.seconds / total * 100).rounded())) %" : "")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .font(.caption)
                    ProgressView(value: most > 0 ? min(share.seconds / most, 1) : 0)
                        .tint(Color(.accent))
                }
                .accessibilityElement(children: .combine)
            }
        }
        .recapPanel(isStop: true)
    }
}

/// The time by day of a month, or by month.
private struct RecapChart: View {
    let span: Recap.Span
    let unit: Calendar.Component
    let period: DateInterval
    let bars: [Recap.Bar]

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(verbatim: unit == .day ? "По дням" : unit == .month ? "По месяцам" : "По годам")
                .font(.headline)
            Chart(bars) { bar in
                BarMark(x: .value("Дата", bar.date, unit: unit), y: .value("Часы", bar.seconds / 3600), width: width)
                    .foregroundStyle(Color(.accent))
                    .cornerRadius(5)
                    .accessibilityLabel(Text(verbatim: bar.date.russian(unit == .day ? .dateTime.day().month(.wide) : unit == .month ? .dateTime.month(.wide).year() : .dateTime.year())))
                    .accessibilityValue(Text(verbatim: Recap.time(bar.seconds)))
            }
            // Whole, so the days without a viewing show as gaps.
            .chartXScale(domain: whole)
            .chartXAxis {
                AxisMarks(values: labelled) { value in
                    if let date = value.as(Date.self) {
                        AxisValueLabel(anchor: .top) {
                            Text(verbatim: label(date))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine().foregroundStyle(.white.opacity(0.15))
                    AxisValueLabel {
                        if let hours = value.as(Double.self) {
                            Text(verbatim: Recap.time(hours * 3600))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .frame(height: 340)
        }
        .recapPanel(isStop: true)
    }

    /// The period with its first and last bar whole: all the time starts on the day of the first viewing, and the bar of that
    /// year would stick out of the panel.
    private var whole: ClosedRange<Date> {
        let calendar = Calendar.current
        let start = calendar.dateInterval(of: unit, for: period.start)?.start ?? period.start
        let end = calendar.dateInterval(of: unit, for: period.end.addingTimeInterval(-1))?.end ?? period.end
        return min(start, period.start) ... max(end, period.end)
    }

    /// How many bars there's room for.
    private var count: Int { Calendar.current.dateComponents([unit], from: period.start, to: period.end).value(for: unit) ?? 1 }

    /// The first months of all the time: a few bars don't spread over the whole panel.
    private var width: MarkDimension { span == .all && count < 8 ? .fixed(90) : .automatic }

    /// The middles of the bars with a name under them: every other day; all the months of a year or all the years, and
    /// fewer the more there are.
    private var labelled: [Date] {
        let calendar = Calendar.current
        let step = unit == .day ? 2 : max(1, Int((Double(count) / (unit == .year ? 14 : 12)).rounded(.up)))
        let first = calendar.dateInterval(of: unit, for: period.start)?.start ?? period.start
        return stride(from: 0, through: count, by: step).compactMap { offset in
            guard let day = calendar.date(byAdding: unit, value: offset, to: first), day < period.end,
                  let bar = calendar.dateInterval(of: unit, for: day) else { return nil }
            return bar.start.addingTimeInterval(bar.duration / 2)
        }
    }

    private func label(_ date: Date) -> String {
        switch span {
        case .month: "\(Calendar.current.component(.day, from: date))"
        case .year: date.russian(.dateTime.month(.abbreviated))
        case .all where unit == .year: "\(Calendar.current.component(.year, from: date))"
        case .all: date.russian(.dateTime.month(.abbreviated).year(.twoDigits))
        }
    }
}

/// A square a day, a column a week: the brighter, the longer was watched.
private struct RecapCalendar: View {
    let period: DateInterval
    let bars: [Recap.Bar]

    private static let gap: CGFloat = 4
    private static let square: CGFloat = 24
    private static let names: CGFloat = 40
    private static let top: CGFloat = 28

    var body: some View {
        let seconds = Dictionary(bars.map { ($0.date, $0.seconds) }) { $0 + $1 }.filter { $0.key >= period.start && $0.key < period.end }
        let weeks = Recap.weeks(period)
        VStack(alignment: .leading, spacing: 20) {
            Text("Календарь просмотров")
                .font(.headline)
            GeometryReader { proxy in
                // A whole year fits: the squares shrink.
                let size = min(Self.square, max(8, (proxy.size.width - Self.names) / CGFloat(max(weeks.count, 1)) - Self.gap))
                HStack(alignment: .top, spacing: Self.gap) {
                    weekdays(size)
                    ForEach(weeks.indices, id: \.self) { index in
                        VStack(spacing: Self.gap) {
                            month(weeks[index], isFirst: index == 0, size)
                            ForEach(0 ..< 7, id: \.self) { row in
                                cell(weeks[index][row], seconds, size)
                            }
                        }
                    }
                }
            }
            .frame(height: 7 * (Self.square + Self.gap) + Self.top)
            // Hundreds of days are nothing to listen through; the facts under them say what matters.
            .accessibilityHidden(true)
            facts(seconds)
        }
        .recapPanel(isStop: true)
    }

    private func weekdays(_ size: CGFloat) -> some View {
        let names = ["Вс", "Пн", "Вт", "Ср", "Чт", "Пт", "Сб"]
        return VStack(alignment: .leading, spacing: Self.gap) {
            Color.clear.frame(height: Self.top)
            ForEach(0 ..< 7, id: \.self) { row in
                // Every other one, or they crowd.
                Text(verbatim: row.isMultiple(of: 2) ? names[(Calendar.current.firstWeekday - 1 + row) % 7] : "")
                    .fixedSize()
                    .frame(height: size)
            }
        }
        .font(.system(size: 18))
        .foregroundStyle(.secondary)
        .frame(width: Self.names - Self.gap, alignment: .leading)
    }

    /// Over the week with the month's first day, and over the first one unless the next month starts right after.
    private func month(_ week: [Date?], isFirst: Bool, _ size: CGFloat) -> some View {
        let days = week.compactMap { $0 }
        let calendar = Calendar.current
        let start = days.first { calendar.component(.day, from: $0) == 1 }
            ?? (isFirst ? days.first.flatMap { calendar.component(.day, from: $0) <= 15 ? $0 : nil } : nil)
        return Text(verbatim: start?.russian(.dateTime.month(.abbreviated)) ?? "")
            .font(.system(size: 18))
            .foregroundStyle(.secondary)
            .fixedSize()
            .frame(width: size, height: Self.top, alignment: .leading)
    }

    @ViewBuilder
    private func cell(_ day: Date?, _ seconds: [Date: Double], _ size: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
        if let day, day <= .now {
            shape
                .fill(Self.colour(seconds[day] ?? 0))
                .overlay { if Calendar.current.isDateInToday(day) { shape.strokeBorder(.white.opacity(0.6), lineWidth: 2) } }
                .frame(width: size, height: size)
        } else {
            // Still to come: only an outline.
            shape
                .strokeBorder(day == nil ? Color.clear : Color.white.opacity(0.12), lineWidth: 1)
                .frame(width: size, height: size)
        }
    }

    /// Up to half an hour, an hour and a half, three hours, more.
    private static func colour(_ seconds: Double) -> Color {
        switch seconds {
        case ...0: .white.opacity(0.1)
        case ..<1800: Color(.accent).opacity(0.35)
        case ..<5400: Color(.accent).opacity(0.55)
        case ..<10800: Color(.accent).opacity(0.78)
        default: Color(.accent)
        }
    }

    private func facts(_ seconds: [Date: Double]) -> some View {
        HStack(spacing: 40) {
            Text(verbatim: "Больше всего дней подряд: \(Recap.longestRun(Set(seconds.keys)))")
            if let longest = Recap.longestDay(seconds) {
                Text(verbatim: "Самый долгий день: \(longest.day.russian(.dateTime.day().month(.wide))), \(Recap.time(longest.seconds))")
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }
}
