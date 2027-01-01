import ComposableArchitecture
import SwiftUI

struct PersonView: View {
    let store: StoreOf<PersonFeature>

    var body: some View {
        LoadedView(state: store.details) {
            store.send(.reload)
        } content: { person in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Metrics.rowGap) {
                    HStack(spacing: 60) {
                        SiteImage(url: person.hphoto.isEmpty ? person.photo : person.hphoto, size: CGSize(width: 300, height: 300), alignment: .top)
                            .clipShape(.circle)
                        VStack(alignment: .leading, spacing: 14) {
                            Text(verbatim: person.nameRu)
                                .font(.title.bold())
                            ForEach(facts(person), id: \.self) { Text(verbatim: $0) }
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }
                    ForEach(roles(person)) { role in
                        ShelfRow(title: role.title, items: role.movies) { PosterCard(movie: $0).posterMenu($0) }
                    }
                }
            }
            .scrollClipDisabled()
        }
        .onAppear { store.send(.onAppear) }
    }

    private func facts(_ person: PersonDetailed) -> [String] {
        [
            person.nameOrig,
            person.career,
            joined("Дата рождения", person.birthDate, person.birthPlace),
            joined("Дата смерти", person.deathDate, person.deathPlace),
            person.height.map { "Рост: \($0)" },
        ].compactMap { $0 }.filter { !$0.isEmpty }
    }

    private func joined(_ title: String, _ parts: String?...) -> String? {
        let parts = parts.compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : "\(title): \(parts.joined(separator: ", "))"
    }

    private struct Role: Identifiable {
        let title: String
        let movies: [MovieSimple]
        var id: String { title }
    }

    private func roles(_ person: PersonDetailed) -> [Role] {
        let roles: [(String, [MovieSimple]?)] = [
            ("Актёр", person.actorMovies), ("Актриса", person.actressMovies), ("Режиссёр", person.directorMovies),
            ("Продюсер", person.producerMovies), ("Сценарист", person.screenwriterMovies), ("Оператор", person.operatorMovies),
            ("Монтажёр", person.editorMovies), ("Художник", person.artistMovies), ("Композитор", person.composerMovies),
        ]
        return roles.compactMap { title, movies in
            guard let movies, !movies.isEmpty else { return nil }
            return Role(title: title, movies: movies)
        }
    }
}
