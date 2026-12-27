import ComposableArchitecture
import Defaults
import SwiftUI

/// «Скоро выйдет»: the next episode of each series in «Смотрю» by day, then the titles awaited with «Ждать выхода».
struct UpcomingView: View {
    let store: StoreOf<WatchingLaterFeature>

    @Default(.releaseReminders) private var reminders
    @Default(.isLoggedIn) private var isLoggedIn
    @Environment(\.openRoute) private var openRoute

    private struct Day: Identifiable {
        let title: String
        let series: [SeriesReleases]
        var id: String { title }
    }

    var body: some View {
        // On the minute: «Сегодня» moves on while the page is open.
        TimelineView(.everyMinute) { context in
            if store.releases.isEmpty, reminders.isEmpty {
                if isLoggedIn, !store.hasAnswer {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .focusable()
                } else {
                    EmptyMessage(text: "Здесь появятся новые серии того, что вы смотрите, и фильмы, которые вы ждёте", symbol: "calendar")
                }
            } else {
                list(now: context.date)
            }
        }
        .onAppear { if isLoggedIn { store.send(.onAppear) } }
    }

    private func list(now: Date) -> some View {
        MediaList {
            ForEach(days(now: now)) { day in
                MediaListHeading(text: day.title)
                ForEach(day.series) { series in
                    row(series.movie, detail: detail(series), note: note(series))
                }
            }
            if !reminders.isEmpty {
                MediaListHeading(text: "Ждёте выхода")
                ForEach(reminders.sorted { ($0.day ?? .distantFuture) < ($1.day ?? .distantFuture) }) { reminder in
                    row(reminder.movie, detail: reminder.availableSince != nil ? "Уже можно смотреть" : reminder.releaseDate ?? "Дата пока неизвестна", note: nil)
                        .contextMenu {
                            Button("Не ждать", role: .destructive) { reminders.removeAll { $0.id == reminder.id } }
                        }
                }
            }
        }
    }

    private func row(_ movie: MovieSimple, detail: String, note: String?) -> some View {
        MediaRow(title: movie.name ?? "", detail: detail, poster: movie.poster ?? "") {
            openRoute(.details(movie))
        } trailing: {
            if let note { Text(verbatim: note) }
        }
    }

    /// The late ones together, then day by day.
    private func days(now: Date) -> [Day] {
        let late = store.releases.filter { $0.late != nil }
        let byDay = Dictionary(grouping: store.releases.filter { $0.late == nil }) { $0.next?.day ?? .distantFuture }
        let waiting = late.isEmpty ? [] : [Day(title: "Ждём на сайте", series: late)]
        return waiting + byDay.keys.sorted().map { day in
            let title = [ReleaseDay.title(day, now: now), ReleaseDay.countdown(day, now: now)].compactMap { $0 }.joined(separator: " · ")
            return Day(title: title, series: byDay[day] ?? [])
        }
    }

    /// «2 сезон, 11 серия · «Пилот»».
    private func detail(_ series: SeriesReleases) -> String {
        guard let next = series.next else { return "" }
        return [next.title, next.name.map { "«\($0)»" }].compactMap { $0 }.joined(separator: " · ")
    }

    private func note(_ series: SeriesReleases) -> String? {
        if let late = series.late { return "Вышла \(ReleaseDay.short(late.day))" }
        return series.upcoming.dropFirst().first.map { "Следующая \(ReleaseDay.short($0.day))" }
    }
}
