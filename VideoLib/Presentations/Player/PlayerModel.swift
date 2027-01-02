import AVKit
import Combine
import Defaults
import Dependencies
import Kingfisher
import SQLiteData
import SwiftUI

/// What plays and where it was left. The controls are tvOS' own (see `PlayerScreen`); this starts the streams, goes on to
/// the next episode and tells the journal, the site and MyShows how far it got.
@MainActor
@Observable
final class PlayerModel {
    /// Where a stream starts.
    private enum Start {
        /// Where this episode or film was left, in any voice-over.
        case saved
        case at(Double)
    }

    let details: MovieDetailed
    let schedule: EpisodeSchedule
    @ObservationIgnored let player = AVPlayer()

    private(set) var acting: MovieVoiceActing
    private(set) var seasons: [MovieSeason]?
    private(set) var season: MovieSeason?
    private(set) var episode: MovieEpisode?
    private(set) var movie: MovieVideo
    private(set) var quality: String

    /// The stream is being asked for. From when the player has it, the wheel is the system's.
    private(set) var isLoading = true
    private(set) var error: String?
    /// A short line over the picture: where it resumed, or why it couldn't switch.
    private(set) var notice: String?
    /// The credits are on.
    private(set) var isEnding = false
    /// The next episode starts by itself in so many seconds (see `ViewingRule.nextIn`).
    private(set) var nextIn: Int?
    /// «Смотреть титры»: not offered any more until the episode's end.
    private(set) var isNextPutAway = false
    /// The last thing there was to play has ended: the player closes.
    private(set) var isFinished = false
    /// It ended (see `isFinished`) or can't go on (see `error`).
    @ObservationIgnored var onStop: (() -> Void)?
    /// Watched on this Apple TV, in any voice-over (see `LocalWatched`).
    private(set) var watchedHere = LocalWatched()

    /// Whose history it's watched into: signed in to another account since, nothing more is kept or sent.
    @ObservationIgnored private let account = Defaults[.historyAccount]
    @ObservationIgnored private let myShowsTitle: MyShowsItem
    @ObservationIgnored private var stream: StreamItem?
    @ObservationIgnored private var start: Start
    /// The journal is hearing how far it got.
    @ObservationIgnored private var recording: Task<Bool, Never>?
    @ObservationIgnored private var isOpen = false
    /// The episode whose stream didn't come: «Повторить» asks for it again.
    @ObservationIgnored private var failed: (season: MovieSeason, episode: MovieEpisode)?
    /// Where it starts is settled: from here on the player's own time counts.
    @ObservationIgnored private var isPlaced = false
    @ObservationIgnored private var isEnded = false
    @ObservationIgnored private var time = 0.0
    @ObservationIgnored private var ticks = 0
    /// Seconds played of this episode or film since it was opened.
    @ObservationIgnored private var played = 0
    @ObservationIgnored private var subtitles: String?
    @ObservationIgnored private var subtitleGroup: AVMediaSelectionGroup?
    @ObservationIgnored private var observations: [Task<Void, Never>] = []
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var switching: Task<Void, Never>?
    @ObservationIgnored private var noticeTimer: Task<Void, Never>?

    @ObservationIgnored @Dependency(\.movieDetailsRepository) private var repository
    @ObservationIgnored @Dependency(\.defaultDatabase) private var database

    /// - Parameter place: where it's on already, nil to start as chosen.
    init(_ data: PlayerData, from place: Double? = nil) {
        details = data.details
        schedule = EpisodeSchedule(data.details.schedule)
        acting = data.selectedActing
        seasons = data.seasons
        season = data.selectedSeason
        episode = data.selectedEpisode
        movie = data.movie
        quality = data.selectedQuality
        start = if data.startOver { .at(0) } else if let place { .at(place) } else { .saved }
        myShowsTitle = MyShowsItem(details: data.details, season: nil, episode: nil, acting: nil)
    }

    // MARK: What's on

    var isSeries: Bool { seasons != nil && season != nil && episode != nil }

    /// «2 сезон, 5 серия · Пилот».
    var subtitle: String {
        guard let season, let episode else { return acting.name }
        let name = schedule.entry(season: season.seasonId, episode: episode.episodeId)?.name
        return ["\(HistoryText.numbered(season.seasonId, "сезон")), \(HistoryText.numbered(episode.episodeId, "серия"))", name].compactMap { $0 }.joined(separator: " · ")
    }

    var next: (season: MovieSeason, episode: MovieEpisode)? {
        guard let seasons, let season, let episode else { return nil }
        if let next = season.episodes.element(after: episode) { return (season, next) }
        guard let nextSeason = seasons.element(after: season), let first = nextSeason.episodes.first else { return nil }
        return (nextSeason, first)
    }

    private var duration: Double? {
        guard let seconds = player.currentItem?.duration.seconds, seconds.isFinite, seconds > 0 else { return nil }
        return seconds
    }

    /// Where it is now, if it's the same episode or film.
    func place(of data: PlayerData) -> Double? {
        guard isPlaced, !isEnded, data.selectedSeason?.seasonId == season?.seasonId, data.selectedEpisode?.episodeId == episode?.episodeId else { return nil }
        return time
    }

    /// The episode that was on last; nil for a film.
    var stop: MovieSelectionFeature.Stop? {
        guard let season, let episode else { return nil }
        return .init(acting: acting.translatorId, season: season.seasonId, episode: episode.episodeId)
    }

    private var isOwnHistory: Bool { account == nil || account == Defaults[.historyAccount] }

    private var viewingItem: ViewingLog.Item {
        .init(path: details.movieId, name: details.nameRussian, poster: details.poster, acting: acting, season: season, episode: episode)
    }

    // MARK: Opening and closing

    func open() {
        guard !isOpen else { return }
        isOpen = true
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        // The subtitles are the ones chosen here, not the system's guess.
        player.appliesMediaSelectionCriteriaAutomatically = false
        LocalWatched.rememberNames((details.voiceActing ?? []) + [acting])
        Task { [voiceId = acting.voiceId] in
            subtitles = try? await database.read { db in try SelectPosition.where { $0.id.eq(voiceId) }.fetchOne(db) }?.subtitles
            await readWatched()
            // Closed meanwhile.
            if isOpen { load() }
        }
    }

    /// The player is closed: how far it got is told even though the screen is gone.
    func close() {
        report(isClosing: true)
        isOpen = false
        switching?.cancel()
        noticeTimer?.cancel()
        unload()
    }

    /// Once the journal has all it was told.
    func recorded() async { _ = await recording?.value }

    /// The remote's Home button: nothing plays unseen, and the system may end the app.
    func pause() { player.pause() }

    func retry() {
        if let failed { return play(failed.season, failed.episode) }
        error = nil
        load()
    }

    private func readWatched() async {
        watchedHere = (try? await database.read { [voiceId = acting.voiceId] db in try LocalWatched.read(db, titleId: voiceId) }) ?? LocalWatched()
    }

    // MARK: Choices

    func select(quality: String) {
        guard quality != self.quality else { return }
        self.quality = quality
        if let id = details.movieId.id { Defaults[.titleQualities][id] = quality }
        restart()
    }

    func play(_ season: MovieSeason, _ episode: MovieEpisode) {
        guard season != self.season || episode != self.episode || error != nil else { return }
        report(isClosing: true)
        unload()
        error = nil
        isLoading = true
        switching?.cancel()
        switching = Task { [acting, favs = details.favs] in
            do {
                let movie = try await repository.getMovieVideo(voiceActing: acting, season: season, episode: episode, favs: favs)
                guard !Task.isCancelled else { return }
                (self.season, self.episode, self.movie) = (season, episode, movie)
                failed = nil
                start = .saved
                load()
                await readWatched()
            } catch {
                guard !Task.isCancelled else { return }
                failed = (season, episode)
                fail(error.kpMessage)
            }
        }
    }

    /// The next episode starts by itself at the end of this one.
    var startsNext: Bool { Defaults[.autoNextEpisode] && next != nil }

    /// «Смотреть титры»; the next episode still starts after them.
    func putNextAway() { isNextPutAway = true }

    func playNext() {
        if let next { play(next.season, next.episode) }
    }

    /// Another voice-over of the same episode, at the same spot. What's on plays until its stream is here.
    func select(acting: MovieVoiceActing) {
        guard acting.variant != self.acting.variant else { return }
        say("Озвучка: \(acting.name)…", for: 8)
        switching?.cancel()
        switching = Task { [favs = details.favs, isSeries, season, episode] in
            do {
                var found: (seasons: [MovieSeason], season: MovieSeason, episode: MovieEpisode)?
                if isSeries, let season, let episode, let id = details.movieId.id {
                    let seasons = try await repository.getSeriesSeasons(movieId: id, voiceActing: acting, favs: favs)
                    guard let newSeason = seasons.first(where: { $0.seasonId == season.seasonId }),
                          let newEpisode = newSeason.episodes.first(where: { $0.episodeId == episode.episodeId })
                    else { return say("В озвучке «\(acting.name)» нет этой серии") }
                    found = (seasons, newSeason, newEpisode)
                }
                let movie = try await repository.getMovieVideo(voiceActing: acting, season: found?.season, episode: found?.episode, favs: favs)
                guard !Task.isCancelled else { return }
                guard !movie.needPremium else { return say("Озвучка «\(acting.name)» доступна только с Premium") }
                report()
                self.acting = acting
                if let found { (seasons, self.season, self.episode) = (found.seasons, found.season, found.episode) }
                self.movie = movie
                say("Озвучка: \(acting.name)")
                restart()
            } catch {
                guard !Task.isCancelled else { return }
                say("Не получилось переключить озвучку")
            }
        }
    }

    // MARK: Streams

    /// The same episode or film again, in the quality and voice-over chosen now, from where it is.
    private func restart() {
        if isPlaced { start = .at(time) }
        unload()
        error = nil
        load()
    }

    private func load() {
        unload()
        isLoading = true
        guard !movie.needPremium else { return fail("Это можно смотреть только с Premium.") }
        guard let urls = movie.getClosestTo(quality: quality)?.compactMap(\.hls), let stream = StreamItem(urls: urls, subtitles: movie.subtitles, thumbnails: movie.thumbnails, start: startPlace) else {
            return fail("Для этого видео нет доступного качества.")
        }
        self.stream = stream
        let item = stream.item
        describe(item)
        observe(item)
        player.replaceCurrentItem(with: item)
        isLoading = false
    }

    private func unload() {
        for observation in observations { observation.cancel() }
        observations = []
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
        stream = nil
        subtitleGroup = nil
        (isPlaced, isEnded, isEnding, ticks, played) = (false, false, false, 0, 0)
        (nextIn, isNextPutAway) = (nil, false)
        ViewingLog.isPlaying(nil)
    }

    private func fail(_ message: String) {
        report()
        // «Повторить» goes on from there.
        if isPlaced { start = .at(time) }
        unload()
        isLoading = false
        error = message
        onStop?()
    }

    private func observe(_ item: AVPlayerItem) {
        observe(item.publisher(for: \.status)) { [weak item] model, status in
            switch status {
            case .readyToPlay: if let item { model.ready(item) }
            case .failed: model.fail((item?.error).map { handleError($0).kpMessage } ?? "Не удалось начать просмотр.")
            default: break
            }
        }
        observe(player.publisher(for: \.timeControlStatus).removeDuplicates()) { model, status in
            guard status == .paused, model.isPlaced, !model.isEnded else { return }
            model.ticks = 0
            model.report()
        }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 1), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.tick(time.seconds) }
        }

        let center = NotificationCenter.default
        observations.append(Task { [weak self] in
            for await _ in center.notifications(named: AVPlayerItem.didPlayToEndTimeNotification, object: item) { self?.ended() }
        })
        observations.append(Task { [weak self] in
            for await _ in center.notifications(named: AVPlayerItem.failedToPlayToEndTimeNotification, object: item) {
                self?.fail("Просмотр прервался. Проверьте интернет и попробуйте ещё раз.")
            }
        })
        observations.append(Task { [weak self] in
            for await _ in center.notifications(named: AVPlayerItem.mediaSelectionDidChangeNotification, object: item) { self?.subtitlesChanged(item) }
        })
    }

    private func observe<P: Publisher>(_ publisher: P, _ handler: @escaping (PlayerModel, P.Output) -> Void) where P.Failure == Never {
        observations.append(Task { [weak self] in
            for await value in publisher.buffer(size: 32, prefetch: .byRequest, whenFull: .dropOldest).values {
                guard let self, !Task.isCancelled else { return }
                handler(self, value)
            }
        })
    }

    /// The stream is there: the subtitles, then the place to start from, then it plays.
    private func ready(_ item: AVPlayerItem) {
        guard !isPlaced, item === player.currentItem else { return }
        observations.append(Task { [weak self] in
            await self?.chooseSubtitles(item)
            await self?.begin(item)
        })
        let (acting, season, episode, subtitles, isOwn) = (acting, season, episode, subtitles, isOwnHistory)
        Task { [database] in
            guard isOwn else { return }
            try? await database.write { db in
                try SelectPosition.upsert {
                    SelectPosition.Draft(id: acting.voiceId, acting: acting.translatorId, season: season?.seasonId, episode: episode?.episodeId, subtitles: subtitles)
                }
                .execute(db)
            }
        }
    }

    /// Where to start from, before the stream's length is known: it's then loaded from there at once.
    private var startPlace: @Sendable () async -> Double {
        let (start, voiceId, key) = (start, acting.voiceId, Viewing.itemKey(season?.seasonId, episode?.episodeId))
        return {
            switch start {
            case let .at(seconds):
                return seconds
            case .saved:
                let place = Viewing.latest(await ViewingLog.played(voiceId))[key]?.place ?? 0
                // In the first seconds or watched: from the start.
                return place < ViewingRule.leastPlace || place >= ViewingRule.watched ? 0 : place
            }
        }
    }

    private func begin(_ item: AVPlayerItem) async {
        var position = await startPlace()
        if case .saved = start {
            // In the credits: from the start too.
            if position > (duration ?? .infinity) - ViewingRule.credits { position = 0 }
            if position >= ViewingRule.least { say("Продолжаем с \(position.clock)") }
        }
        guard !Task.isCancelled, item === player.currentItem else { return }
        if abs(player.currentTime().seconds - position) > 1 {
            // Before it plays, so the picture doesn't flash the start.
            _ = await player.seek(to: CMTime(seconds: position, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            guard !Task.isCancelled, item === player.currentItem else { return }
        }
        time = position
        isPlaced = true
        player.play()
    }

    /// Every second of playback.
    private func tick(_ seconds: Double) {
        guard isPlaced, !isEnded, seconds.isFinite else { return }
        time = seconds
        guard let duration else { return }
        let isEnding = seconds >= duration - ViewingRule.credits
        if isEnding != self.isEnding { self.isEnding = isEnding }
        if !isEnding, isNextPutAway { isNextPutAway = false }
        let nextIn = isEnding && startsNext ? ViewingRule.nextIn(duration - seconds) : nil
        if nextIn != self.nextIn { self.nextIn = nextIn }
        guard player.timeControlStatus == .playing else { return }
        if isOwnHistory { ViewingLog.isPlaying(.init(item: viewingItem, position: min(seconds, duration).rounded(), duration: duration)) }
        ticks += 1
        played += 1
        guard ticks >= 15 else { return }
        ticks = 0
        report()
    }

    private func ended() {
        guard !isEnded, isPlaced else { return }
        report(position: duration, isClosing: true)
        isEnded = true
        if startsNext { return playNext() }
        isFinished = true
        onStop?()
    }

    // MARK: Subtitles

    private func chooseSubtitles(_ item: AVPlayerItem) async {
        guard let group = try? await item.asset.loadMediaSelectionGroup(for: .legible), item === player.currentItem else { return }
        item.select(subtitles.flatMap { tag in group.options.first { $0.extendedLanguageTag == tag } }, in: group)
        subtitleGroup = group
    }

    /// Chosen in the player's own menu: kept for the next episode and the next time.
    private func subtitlesChanged(_ item: AVPlayerItem) {
        guard let subtitleGroup, item === player.currentItem else { return }
        let chosen = item.currentMediaSelection.selectedMediaOption(in: subtitleGroup)?.extendedLanguageTag
        guard chosen != subtitles else { return }
        subtitles = chosen
        guard isOwnHistory else { return }
        Task { [database, acting, season, episode] in
            try? await database.write { db in
                try SelectPosition.upsert {
                    SelectPosition.Draft(id: acting.voiceId, acting: acting.translatorId, season: season?.seasonId, episode: episode?.episodeId, subtitles: chosen)
                }
                .execute(db)
            }
        }
    }

    // MARK: Where it was left

    /// Tells the journal, the site and MyShows how far this episode or film got.
    private func report(position: Double? = nil, isClosing: Bool = false) {
        // Played to its end: they already heard it was watched.
        guard isOwnHistory, isPlaced, !isEnded, let duration else { return }
        let position = Int(min(position ?? time, duration).rounded())
        let total = Int(duration.rounded())
        guard position > 0 else { return }
        let (viewed, acting, season, episode) = (viewingItem, acting, season, episode)

        // The credits count as watched.
        let isWatched = Double(position) >= duration - ViewingRule.credits
        // The site takes for watched whatever it hears of: not a video started by accident and closed at once.
        let isForSite = isWatched || Double(played) >= ViewingRule.least
        let percent = isWatched ? 100 : Double(position) / duration * 100
        let name = season.flatMap { season in episode.flatMap { schedule.entry(season: season.seasonId, episode: $0.episodeId)?.name } }
        let scrobbled = myShowsTitle.with(season: season, episode: episode, episodeTitle: name, acting: acting, runtime: Int((duration / 60).rounded()))

        // Its own tasks: they outlive the player.
        Task.detached { await MyShowsScrobbler.shared.progress(scrobbled, percent: percent, final: isClosing) }
        let recording = Task.detached { await ViewingLog.record(viewed, position: Double(position), duration: duration, finished: isWatched) }
        self.recording = recording
        Task.detached {
            let filmEnded = await recording.value
            // On disk before anything is sent: the site may not answer before the app is gone.
            if filmEnded { WatchLibrary.keepTick(viewed.titleId, true) }
            if isForSite { await SiteMarks.shared.report(SiteMark(acting: acting, season: season, episode: episode, position: position, total: total)) }
            if filmEnded { _ = await SiteWatchedQueue.shared.run { await WatchLibrary.tick(viewed.titleId, true) } }
        }
    }

    // MARK: On screen

    private func say(_ text: String, for seconds: Double = 3) {
        notice = text
        noticeTimer?.cancel()
        noticeTimer = Task {
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            notice = nil
        }
    }

    /// What tvOS shows over the timeline and in «Инфо».
    private func describe(_ item: AVPlayerItem) {
        // The size of the title is the system's: with the episode in it a long one takes two lines.
        let line = isSeries ? "\(subtitle) · \(acting.name)" : acting.name
        var metadata = [
            Self.metadata(.commonIdentifierTitle, details.nameRussian as NSString),
            Self.metadata(.iTunesMetadataTrackSubTitle, line as NSString),
            Self.metadata(.commonIdentifierDescription, details.description as NSString),
        ]
        if let genres = details.genres, !genres.isEmpty {
            metadata.append(Self.metadata(.quickTimeMetadataGenre, genres.prefix(2).map(\.name).joined(separator: ", ") as NSString))
        }
        if let age = details.ageRestriction, !age.isEmpty {
            metadata.append(Self.metadata(.iTunesMetadataContentRating, age as NSString))
        }
        item.externalMetadata = metadata
        guard let url = URL(string: details.poster) else { return }
        observations.append(Task {
            guard let image = try? await KingfisherManager.shared.retrieveImage(with: url).image,
                  // Off the main thread: a large poster takes a while, just as the film starts.
                  let data = await Task.detached(operation: { image.pngData() }).value, !Task.isCancelled
            else { return }
            item.externalMetadata = metadata + [Self.metadata(.commonIdentifierArtwork, data as NSData)]
        })
    }

    private static func metadata(_ identifier: AVMetadataIdentifier, _ value: any NSCopying & NSObjectProtocol) -> AVMetadataItem {
        let item = AVMutableMetadataItem()
        item.identifier = identifier
        item.value = value
        item.extendedLanguageTag = "und"
        return item
    }
}
