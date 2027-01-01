import AVKit
import SwiftUI

/// The player over the app (see `PlayerStage`). The remote's «Назад» closes it.
struct PlayerView: View {
    let session: PlayerSession

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    private var model: PlayerModel { session.model }

    var body: some View {
        ZStack {
            Color.black
            if let error = model.error {
                ContentUnavailableView {
                    Label {
                        Text(verbatim: error)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle")
                    }
                } actions: {
                    Button("Повторить") { model.retry() }
                    Button("Закрыть") { dismiss() }
                }
            } else {
                PlayerScreen(session: session, choices: PlayerChoices(model))
                if model.isLoading { ProgressView() }
            }
        }
        .ignoresSafeArea()
        .overlay(alignment: .top) {
            if let notice = model.notice {
                Text(verbatim: notice)
                    .font(.callout)
                    .padding(.horizontal, 30)
                    .padding(.vertical, 16)
                    .background(.regularMaterial, in: .capsule)
                    .padding(.top, 20)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: model.notice)
        .onAppear { session.appeared() }
        .onDisappear { PlayerStage.shared.disappeared(session) }
        // In the corner of the screen it plays on.
        .onChange(of: scenePhase) { _, phase in if phase == .background, !session.isInPicture { model.pause() } }
    }
}

/// What the player's menus offer, read in SwiftUI so that a change of it reaches them.
struct PlayerChoices: Equatable {
    let qualities: [String]
    let quality: String
    let actings: [MovieVoiceActing]
    let acting: MovieVoiceActing
    let isSeries: Bool
    /// The credits are on and there's a next episode.
    let offersNext: Bool
    /// It starts by itself, and in how long; nil seconds: more than a minute.
    let startsNext: Bool
    let nextIn: Int?

    @MainActor init(_ model: PlayerModel) {
        qualities = model.movie.getAvailableQualities().reversed()
        quality = model.quality
        actings = model.details.voiceActing ?? []
        acting = model.acting
        isSeries = model.isSeries
        offersNext = model.isEnding && model.next != nil && !model.isNextPutAway
        startsNext = offersNext && model.startsNext
        nextIn = offersNext ? model.nextIn : nil
    }
}

/// tvOS' own player: the timeline, the remote's gestures and the subtitles are the system's; the quality, the voice-over
/// and the episodes are added to it.
private struct PlayerScreen: UIViewControllerRepresentable {
    let session: PlayerSession
    let choices: PlayerChoices

    private var model: PlayerModel { session.model }

    /// Always the same one: it comes back here from the corner of the screen.
    func makeUIViewController(context _: Context) -> AVPlayerViewController { session.controller }

    func updateUIViewController(_ controller: AVPlayerViewController, context _: Context) {
        // Set again, an open menu would close.
        guard session.shown != choices else { return }
        let old = session.shown
        session.shown = choices
        if old?.menus != choices.menus { controller.transportBarCustomMenuItems = menus() }
        if old?.nextActions != choices.nextActions { controller.contextualActions = nextActions() }
    }

    /// Over the credits.
    private func nextActions() -> [UIAction] {
        guard choices.offersNext else { return [] }
        let title = choices.nextIn.map { "Следующая серия через \($0) с" } ?? "Следующая серия"
        let next = UIAction(title: title, image: UIImage(systemName: "forward.end.fill")) { [model] _ in model.playNext() }
        return choices.startsNext ? [next, UIAction(title: "Смотреть титры") { [model] _ in model.putNextAway() }] : [next]
    }

    private func menus() -> [UIMenuElement] {
        var menus: [UIMenuElement] = []
        if choices.actings.count > 1 {
            menus.append(UIMenu(title: "Озвучка", image: UIImage(systemName: "person.wave.2"), options: .singleSelection, children: choices.actings.map { acting in
                UIAction(title: acting.isDirector == "1" ? "\(acting.name) · реж. версия" : acting.name, state: acting.variant == choices.acting.variant ? .on : .off) { [model] _ in model.select(acting: acting) }
            }))
        }
        if choices.qualities.count > 1 {
            menus.append(UIMenu(title: "Качество", image: UIImage(systemName: "slider.horizontal.3"), options: .singleSelection, children: choices.qualities.map { quality in
                UIAction(title: quality, state: quality == choices.quality ? .on : .off) { [model] _ in model.select(quality: quality) }
            }))
        }
        return menus
    }
}

/// tvOS moves along the timeline by the finger only while the film is paused. Here a long swipe to the side while it plays
/// pauses it, and the timeline is under the finger; «Назад» or the center go on as they always do.
@MainActor
final class SwipeToScrub: NSObject, UIGestureRecognizerDelegate {
    /// Of the screen's 1920: a finger resting on the remote or brushing it moves less.
    private static let distance: CGFloat = 350

    private let player: AVPlayer
    private weak var view: UIView?
    private var isTaken = false

    init(_ player: AVPlayer) { self.player = player }

    func attach(to view: UIView) {
        let pan = UIPanGestureRecognizer(target: self, action: #selector(moved))
        pan.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirect.rawValue)]
        pan.cancelsTouchesInView = false
        pan.delegate = self
        view.addGestureRecognizer(pan)
        self.view = view
    }

    @objc private func moved(_ pan: UIPanGestureRecognizer) {
        if pan.state == .began { isTaken = false }
        guard pan.state == .began || pan.state == .changed, !isTaken, player.timeControlStatus == .playing else { return }
        let way = pan.translation(in: pan.view)
        // Up or down is for the player's panels: the whole swipe, wherever it turns.
        if abs(way.y) > 150, abs(way.y) > abs(way.x) { return isTaken = true }
        guard abs(way.x) > Self.distance, abs(way.x) > abs(way.y) * 3, isFilmInFocus else { return }
        isTaken = true
        player.pause()
    }

    /// Not a panel or a menu of the player's: there the swipe goes from button to button.
    private var isFilmInFocus: Bool {
        guard let view, let focused = UIFocusSystem.focusSystem(for: view)?.focusedItem else { return false }
        return String(describing: type(of: focused)).contains("FocusContainer")
    }

    func gestureRecognizer(_: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith _: UIGestureRecognizer) -> Bool { true }
}

private extension PlayerChoices {
    var menus: [String] { [quality, acting.variant] + qualities + actings.map(\.variant) }
    var nextActions: [Int] { offersNext ? [startsNext ? 1 : 0, nextIn ?? 0] : [] }
}

/// «Серии» under the timeline: the season that's on, and the others in its menu.
struct PlayerEpisodesView: View {
    let model: PlayerModel

    @State private var chosen: MovieSeason?

    private var season: MovieSeason? { chosen ?? model.season }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if let seasons = model.seasons, seasons.count > 1 {
                Menu(HistoryText.numbered(season?.name ?? "", "сезон")) {
                    ForEach(seasons) { season in
                        Button(HistoryText.numbered(season.name, "сезон")) { chosen = season }
                    }
                }
                .font(.caption)
            }
            if let season {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: 30) {
                            ForEach(season.episodes) { episode in
                                EpisodeTile(
                                    episode: episode,
                                    name: model.schedule.entry(season: season.seasonId, episode: episode.episodeId)?.name,
                                    isCurrent: season == model.season && episode == model.episode,
                                    isStarted: season == model.season && episode == model.episode,
                                    isWatched: model.watchedHere.isWatched(model.acting.voiceId, EpisodePlace(season: season.seasonId, episode: episode.episodeId)),
                                    progress: nil
                                ) {
                                    model.play(season, episode)
                                }
                            }
                        }
                    }
                    .scrollClipDisabled()
                    .onChange(of: model.episode?.id, initial: true) { _, id in
                        if let id { proxy.scrollTo(id, anchor: .center) }
                    }
                }
                .id(season.id)
            }
        }
        .padding(.horizontal, 80)
        // Another voice-over has seasons of its own.
        .onChange(of: model.acting) { chosen = nil }
    }
}
