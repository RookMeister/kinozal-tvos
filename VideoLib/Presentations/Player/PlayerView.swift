import AVKit
import SwiftUI

/// The player over a title's page. The remote's «Назад» closes it.
struct PlayerView: View {
    @State private var model: PlayerModel

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    init(data: PlayerData) {
        _model = State(initialValue: PlayerModel(data))
    }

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
                PlayerScreen(model: model, choices: PlayerChoices(model))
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
        .onAppear { model.open() }
        .onDisappear { model.close() }
        .onChange(of: model.isFinished) { _, isFinished in if isFinished { dismiss() } }
        .onChange(of: scenePhase) { _, phase in if phase == .background { model.pause() } }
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

    @MainActor init(_ model: PlayerModel) {
        qualities = model.movie.getAvailableQualities().reversed()
        quality = model.quality
        actings = model.details.voiceActing ?? []
        acting = model.acting
        isSeries = model.isSeries
        offersNext = model.isEnding && model.next != nil
    }
}

/// tvOS' own player: the timeline, the remote's gestures and the subtitles are the system's; the quality, the voice-over
/// and the episodes are added to it.
private struct PlayerScreen: UIViewControllerRepresentable {
    let model: PlayerModel
    let choices: PlayerChoices

    @MainActor final class Coordinator {
        var shown: PlayerChoices?
        let swipe: SwipeToScrub

        init(_ player: AVPlayer) { swipe = SwipeToScrub(player) }
    }

    func makeCoordinator() -> Coordinator { Coordinator(model.player) }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = model.player
        context.coordinator.swipe.attach(to: controller.view)
        if model.isSeries {
            let episodes = UIHostingController(rootView: PlayerEpisodesView(model: model))
            episodes.title = "Серии"
            episodes.view.backgroundColor = .clear
            episodes.preferredContentSize = CGSize(width: 0, height: 370)
            controller.customInfoViewControllers = [episodes]
        }
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        // Set again, an open menu would close.
        guard context.coordinator.shown != choices else { return }
        let old = context.coordinator.shown
        context.coordinator.shown = choices
        if old?.menus != choices.menus { controller.transportBarCustomMenuItems = menus() }
        if old?.offersNext != choices.offersNext {
            controller.contextualActions = choices.offersNext
                ? [UIAction(title: "Следующая серия", image: UIImage(systemName: "forward.end.fill")) { [model] _ in model.playNext() }]
                : []
        }
    }

    static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator _: Coordinator) {
        controller.player = nil
    }

    private func menus() -> [UIMenuElement] {
        var menus: [UIMenuElement] = []
        if choices.actings.count > 1 {
            menus.append(UIMenu(title: "Озвучка", image: UIImage(systemName: "waveform"), options: .singleSelection, children: choices.actings.map { acting in
                UIAction(title: acting.name, state: acting.translatorId == choices.acting.translatorId ? .on : .off) { [model] _ in model.select(acting: acting) }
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
private final class SwipeToScrub: NSObject, UIGestureRecognizerDelegate {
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
    var menus: [String] { [quality, acting.translatorId] + qualities + actings.map(\.translatorId) }
}

/// «Серии» under the timeline: the season that's on, and the others in its menu.
private struct PlayerEpisodesView: View {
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
