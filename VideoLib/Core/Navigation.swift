import SwiftUI

enum Tabs: Hashable, Identifiable {
    case home
    /// Films, series and the rest: which, is chosen on its page (see `CatalogSection`).
    case catalog
    case collections
    case search
    case watchingLater
    case bookmarks
    /// Every viewing this Apple TV knows of (see `Viewing`).
    case history
    /// What it adds up to.
    case recap
    case upcoming
    case newEpisodes
    case settings

    /// The sidebar, from the top.
    static let menu: [Tabs] = [.search, .home, .catalog, .collections, .watchingLater, .newEpisodes, .upcoming, .bookmarks, .history, .recap, .settings]

    /// Its name in the sidebar.
    var title: String {
        switch self {
        case .home: "Главная"
        case .search: "Поиск"
        case .catalog: "Каталог"
        case .collections: "Подборки"
        case .watchingLater: "Досмотреть"
        case .bookmarks: "Закладки"
        case .history: "История"
        case .recap: "Итоги"
        case .upcoming: "Скоро выйдет"
        case .newEpisodes: "Новые серии"
        case .settings: "Настройки"
        }
    }

    var image: String {
        switch self {
        case .home:
            "house"
        case .search:
            "magnifyingglass"
        case .catalog:
            "square.grid.2x2"
        case .collections:
            "film.stack"
        case .watchingLater:
            "clock.arrow.circlepath"
        case .bookmarks:
            "bookmark"
        case .history:
            "clock"
        case .recap:
            "chart.bar"
        case .upcoming:
            "calendar"
        case .newEpisodes:
            "bell"
        case .settings:
            "gearshape"
        }
    }

    /// Its pages come from the site, which shows them to signed-in accounts only (not the
    /// releases kept here).
    var needsSite: Bool {
        switch self {
        case .history, .recap, .upcoming, .settings:
            false
        default:
            true
        }
    }

    /// Not shown with nobody signed in: only the search and Home are, and they ask to sign in.
    var needAccount: Bool {
        switch self {
        case .catalog, .collections, .watchingLater, .bookmarks, .newEpisodes, .history, .recap, .upcoming:
            true
        default:
            false
        }
    }

    var id: Self {
        self
    }
}

enum Destinations: Hashable, Identifiable {
    case details(MovieSimple)
    /// The title's page with the voice-over and episode choice opened at once («Смотреть» on Home's banner).
    case watch(MovieSimple)
    case country(MovieCountry)
    /// One of Home's rows in full, with the titles the row already has: its first page.
    case category(Categories, [MovieSimple])
    case genre(MovieGenre)
    case collection(MoviesCollection)
    case customList([MovieSimple], String)
    case list(MovieList)
    case person(PersonSimple)

    static func fromNamed(_ item: some Named) -> Destinations {
        if let country = item as? MovieCountry {
            return .country(country)
        } else if let genre = item as? MovieGenre {
            return .genre(genre)
        } else if let person = item as? PersonSimple {
            return .person(person)
        } else if let list = item as? MovieList {
            return .list(list)
        } else if let collection = item as? MoviesCollection {
            return .collection(collection)
        }

        fatalError("Need \"named\" implementation")
    }

    var id: Self {
        self
    }
}
