import Defaults
import SwiftUI

/// «Изменить дату»: when it was really watched, one line or a series' of a day. Nothing goes to the site or MyShows.
/// tvOS has no date picker, so the calendar is the app's own.
struct HistoryDatePage: View {
    let chosen: HistoryChosen

    @Environment(\.dismiss) private var dismiss
    @State private var date: Date
    /// «Как было»: the date from before it was changed by hand.
    @State private var isOriginal = false

    private var lines: [HistoryLine] { chosen.lines }

    init(chosen: HistoryChosen) {
        self.chosen = chosen
        _date = State(initialValue: Self.shown(chosen.lines))
    }

    private static func shown(_ lines: [HistoryLine]) -> Date { min(lines.last?.end ?? .now, .now) }

    /// Of several only the day is chosen: each keeps its own time.
    private var hasTime: Bool { lines.count == 1 && lines.allSatisfy(\.hasTime) }
    private var isMoved: Bool { lines.contains(where: \.isMoved) }
    private var original: Date { min(lines.last.map { $0.original ?? $0.end } ?? .now, .now) }
    private var yesterday: Date { Calendar.current.date(byAdding: .day, value: -1, to: .now) ?? .now }

    private func save() {
        defer { dismiss() }
        // Nothing was chosen.
        guard isOriginal ? isMoved : date != Self.shown(lines) else { return }
        var edits = Defaults[.historyEdits]
        for line in lines {
            let end = isOriginal ? nil : hasTime ? HistoryEdit.date(date, hasTime: true, now: .now) : HistoryEdit.date(line.end, on: date, hasTime: line.hasTime, now: .now)
            edits[line.key] = HistoryEdit.dated(end, after: edits[line.key], now: .now)
        }
        Defaults[.historyEdits] = edits
    }

    /// Another day, the time as it is.
    private func choose(_ day: Date) {
        date = HistoryEdit.date(date, on: day, hasTime: true, now: .now)
        isOriginal = false
    }

    var body: some View {
        HStack(alignment: .center, spacing: 100) {
            VStack(alignment: .leading, spacing: 30) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Когда вы это посмотрели")
                        .font(.title3.bold())
                    Text(verbatim: chosen.fullName)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
                Text(verbatim: ReleaseDay.long(date))
                    .font(.headline)
                HStack(spacing: 24) {
                    Button("Сегодня") { choose(.now) }
                    Button("Вчера") { choose(yesterday) }
                    if isMoved {
                        Button("Как было") { (date, isOriginal) = (original, true) }
                    }
                }
                .font(.callout)
                .focusSection()
                if hasTime { time.focusSection() }
                Button(action: save) {
                    Text("Сохранить").bold().frame(maxWidth: .infinity)
                }
                Text("Меняется только в «Истории» и «Итогах», на сайте и в MyShows всё останется.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(width: 700, alignment: .leading)
            .focusSection()

            HistoryCalendar(day: date, choose: choose)
                .focusSection()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .coverBackground()
    }

    private var time: some View {
        HStack(spacing: 24) {
            Picker("Часы", selection: part(.hour)) {
                ForEach(0 ..< 24, id: \.self) { Text(verbatim: "\($0) ч").tag($0) }
            }
            Picker("Минуты", selection: part(.minute)) {
                // Every five, and the one it has.
                ForEach(Set(stride(from: 0, to: 60, by: 5)).union([part(.minute).wrappedValue]).sorted(), id: \.self) {
                    Text(verbatim: "\($0) мин").tag($0)
                }
            }
        }
        .pickerStyle(.menu)
        .font(.callout)
    }

    private func part(_ unit: Calendar.Component) -> Binding<Int> {
        Binding {
            Calendar.current.component(unit, from: date)
        } set: { new in
            let calendar = Calendar.current
            let hour = unit == .hour ? new : calendar.component(.hour, from: date)
            let minute = unit == .minute ? new : calendar.component(.minute, from: date)
            guard let changed = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: date) else { return }
            (date, isOriginal) = (min(changed, .now), false)
        }
    }
}

/// A month of days, the chosen one marked.
private struct HistoryCalendar: View {
    let day: Date
    let choose: (Date) -> Void

    @State private var month: MonthGrid

    init(day: Date, choose: @escaping (Date) -> Void) {
        self.day = day
        self.choose = choose
        _month = State(initialValue: MonthGrid(of: day))
    }

    private static let cell = CGSize(width: 96, height: 76)
    private static let columns = Array(repeating: GridItem(.fixed(cell.width), spacing: 12), count: 7)

    var body: some View {
        VStack(spacing: 24) {
            HStack {
                arrow("chevron.left", "Раньше", by: -1)
                Spacer()
                Text(verbatim: month.title())
                    .font(.headline)
                Spacer()
                arrow("chevron.right", "Позже", by: 1)
            }
            .focusSection()
            LazyVGrid(columns: Self.columns, spacing: 12) {
                ForEach(MonthGrid.weekdays, id: \.self) {
                    Text(verbatim: $0)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(month.days.indices, id: \.self) { cell(month.days[$0]) }
            }
        }
        .frame(width: 7 * Self.cell.width + 6 * 12)
        // «Сегодня», «Вчера», «Как было» may be in another month.
        .onChange(of: day) { month = MonthGrid(of: day) }
    }

    private func arrow(_ symbol: String, _ name: String, by months: Int) -> some View {
        let new = month.moved(months, now: .now)
        return Button {
            if let new { month = MonthGrid(of: new) }
        } label: {
            Image(systemName: symbol)
        }
        .disabled(new == nil)
        .accessibilityLabel(name)
    }

    @ViewBuilder
    private func cell(_ date: Date?) -> some View {
        if let date {
            let calendar = Calendar.current
            let isChosen = calendar.isDate(date, inSameDayAs: day)
            Button {
                choose(date)
            } label: {
                Text(verbatim: "\(calendar.component(.day, from: date))")
            }
            .buttonStyle(DayButtonStyle(size: Self.cell, isChosen: isChosen, isToday: calendar.isDateInToday(date)))
            .disabled(!MonthGrid.isAvailable(date, now: .now))
            .accessibilityLabel(ReleaseDay.long(date))
            .accessibilityAddTraits(isChosen ? .isSelected : [])
        } else {
            Color.clear.frame(width: Self.cell.width, height: Self.cell.height)
        }
    }
}

private struct DayButtonStyle: ButtonStyle {
    let size: CGSize
    let isChosen: Bool
    let isToday: Bool

    func makeBody(configuration: Configuration) -> some View {
        Day(label: configuration.label, isPressed: configuration.isPressed, style: self)
    }

    private struct Day<Label: View>: View {
        let label: Label
        let isPressed: Bool
        let style: DayButtonStyle

        @Environment(\.isFocused) private var isFocused
        @Environment(\.isEnabled) private var isEnabled

        private var fill: Color { isFocused ? .white : style.isChosen ? Color(.accent) : .white.opacity(0.08) }

        var body: some View {
            label
                .font(.callout.weight(style.isChosen ? .bold : .regular))
                .foregroundStyle(isFocused || style.isChosen ? .black : .white)
                .frame(width: style.size.width, height: style.size.height)
                .background(fill, in: .rect(cornerRadius: 14))
                .overlay {
                    if style.isToday { RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.6), lineWidth: 2) }
                }
                .scaleEffect(isPressed ? 1 : isFocused ? 1.1 : 1)
                .opacity(isEnabled ? 1 : 0.3)
                .animation(.easeOut(duration: 0.15), value: isFocused)
        }
    }
}
