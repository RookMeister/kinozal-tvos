import Foundation

extension MovieDetailed {
    /// The year, from «Год» or, for a film that has only a release date, from that date.
    var displayYear: String? {
        if let year, !year.isEmpty { return year }
        guard let releaseDate, let range = releaseDate.range(of: "(19|20)\\d\\d", options: .regularExpression) else { return nil }
        return String(releaseDate[range])
    }

    /// «2024 · США, Великобритания · Драма, Триллер · 2 ч 4 мин · 16+ · IMDb 8.1 · КП 7.9».
    var factsLine: String {
        var facts: [String] = []
        if let year = displayYear { facts.append(year) }
        if let countries, !countries.isEmpty { facts.append(countries.prefix(2).map(\.name).joined(separator: ", ")) }
        if let genres, !genres.isEmpty { facts.append(genres.prefix(2).map(\.name).joined(separator: ", ")) }
        if let duration, duration > 0 {
            facts.append(duration >= 60 ? "\(duration / 60)\u{a0}ч\u{a0}\(duration % 60)\u{a0}мин" : "\(duration)\u{a0}мин")
        }
        if let ageRestriction, !ageRestriction.isEmpty { facts.append(ageRestriction) }
        // Too long for a line, it breaks before the ratings and not inside them.
        var ratings: [String] = []
        if let imdbRating { ratings.append("IMDb\u{a0}\(Self.text(imdbRating.value))") }
        if let kpRating { ratings.append("КП\u{a0}\(Self.text(kpRating.value))") }
        if imdbRating == nil, kpRating == nil, let rating { ratings.append("Сайт\u{a0}\(Self.text(rating))") }
        if !ratings.isEmpty { facts.append(ratings.joined(separator: "\u{a0}·\u{a0}")) }
        return facts.joined(separator: " · ")
    }

    private static func text(_ rating: Float) -> String { String(format: "%.1f", rating) }
}

extension Double {
    /// Seconds as «12:34», «1:02:03».
    var clock: String {
        let seconds = Int(rounded())
        return seconds < 3600
            ? String(format: "%d:%02d", seconds / 60, seconds % 60)
            : String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
    }
}
