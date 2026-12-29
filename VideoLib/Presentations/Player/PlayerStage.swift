import AVKit
import SwiftUI

/// The player over the app, and the videos that went on in a corner of the screen («картинка в картинке»): those play
/// whatever page is open, so the player isn't any page's own.
@MainActor
@Observable
final class PlayerStage {
    static let shared = PlayerStage()

    /// Whether the player is over the app.
    var isPresented = false {
        didSet {
            guard oldValue, !isPresented else { return }
            let left = onLeave
            onLeave = nil
            left?()
        }
    }

    /// What it shows, until it's off the screen.
    private(set) var session: PlayerSession?

    @ObservationIgnored private var windows: [PlayerSession] = []
    /// Tells the page it was started from.
    @ObservationIgnored private var onLeave: (() -> Void)?

    /// - Parameter onStop: what was on last, each time the video leaves the screen, for the corner too, or is closed there:
    /// the journal knows by then how far it got.
    func play(_ data: PlayerData, onLeave: @escaping () -> Void, onStop: @escaping (MovieSelectionFeature.Stop?) -> Void) {
        // The same title in the corner would tell the journal its own place: here it goes on from there.
        let same = windows.filter { $0.model.details.movieId == data.details.movieId }
        let place = same.compactMap { $0.model.place(of: data) }.first
        for window in same {
            // The page hears of the new one.
            window.onStop = nil
            close(window)
        }
        self.onLeave = onLeave
        let session = PlayerSession(PlayerModel(data, from: place), stage: self)
        session.onStop = onStop
        self.session = session
        isPresented = true
    }

    /// Closes what's over the app; a video in the corner goes on.
    func leave() { isPresented = false }

    /// Signed out or in to another account: nothing of the last one's plays on.
    func closeAll() {
        isPresented = false
        for window in windows { close(window) }
    }

    func close(_ session: PlayerSession) {
        windows.removeAll { $0 === session }
        if self.session === session { isPresented = false }
        session.close()
    }

    /// Its screen is gone: closed, unless it went on in the corner.
    func disappeared(_ session: PlayerSession) {
        if self.session === session {
            guard !isPresented else { return }
            self.session = nil
        }
        if !session.isInPicture { session.close() }
    }

    // MARK: Picture in Picture

    fileprivate func isOnScreen(_ session: PlayerSession) -> Bool { isPresented && self.session === session }

    fileprivate func pictureStarts(_ session: PlayerSession) {
        if !windows.contains(where: { $0 === session }) { windows.append(session) }
    }

    fileprivate func pictureStarted(_ session: PlayerSession) {
        // Two videos changing places: the other one has the screen already.
        guard isOnScreen(session) else { return }
        isPresented = false
        session.tell()
    }

    fileprivate func pictureEnded(_ session: PlayerSession) {
        windows.removeAll { $0 === session }
        if !isOnScreen(session) { session.close() }
    }

    /// Puts it over whatever page is open, at once: the system ends a video that waits for its screen too long. False if
    /// something else is over the pages.
    fileprivate func bringBack(_ session: PlayerSession) -> Bool {
        if !isPresented, Self.isCovered { return false }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            self.session = session
            isPresented = true
        }
        return true
    }

    /// A question or the sign-in page is open: the player can't be shown over it.
    private static var isCovered: Bool {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController?.presentedViewController }
            .contains { !$0.isBeingDismissed }
    }
}

/// One video and its player, from «Смотреть» until it's closed. Pages come and go while it plays in the corner.
@MainActor
final class PlayerSession: NSObject {
    let id = UUID()
    let model: PlayerModel
    let controller = AVPlayerViewController()
    /// What the player's menus were last given.
    var shown: PlayerChoices?
    private(set) var isInPicture = false
    /// Tells the page it was started from (see `PlayerStage.play`).
    var onStop: ((MovieSelectionFeature.Stop?) -> Void)?

    private let swipe: SwipeToScrub
    private unowned let stage: PlayerStage
    /// The system waits for the screen of a video coming out of the corner.
    private var onReturn: ((Bool) -> Void)?

    init(_ model: PlayerModel, stage: PlayerStage) {
        self.model = model
        self.stage = stage
        swipe = SwipeToScrub(model.player)
        super.init()
        controller.player = model.player
        controller.delegate = self
        swipe.attach(to: controller.view)
        if model.isSeries {
            let episodes = UIHostingController(rootView: PlayerEpisodesView(model: model))
            episodes.title = "Серии"
            episodes.view.backgroundColor = .clear
            episodes.preferredContentSize = CGSize(width: 0, height: 370)
            controller.customInfoViewControllers = [episodes]
        }
        model.onStop = { [weak self] in self?.stopped() }
    }

    func appeared() {
        model.open()
        guard let onReturn else { return }
        self.onReturn = nil
        // Once the player is in place.
        Task { onReturn(true) }
    }

    func close() {
        isInPicture = false
        model.close()
        controller.player = nil
        tell()
        onStop = nil
    }

    func tell() {
        guard let onStop else { return }
        Task { [model] in
            await model.recorded()
            onStop(model.stop)
        }
    }

    /// Played to the end, or failed. What went wrong is told on the screen; in the corner there's nowhere to.
    private func stopped() {
        if model.isFinished || isInPicture { stage.close(self) }
    }
}

extension PlayerSession: @preconcurrency AVPlayerViewControllerDelegate {
    /// The stage does it: to the system the player is a part of a page.
    func playerViewControllerShouldAutomaticallyDismissAtPictureInPictureStart(_: AVPlayerViewController) -> Bool { false }

    func playerViewControllerWillStartPictureInPicture(_: AVPlayerViewController) {
        isInPicture = true
        stage.pictureStarts(self)
    }

    func playerViewControllerDidStartPictureInPicture(_: AVPlayerViewController) { stage.pictureStarted(self) }

    func playerViewController(_: AVPlayerViewController, failedToStartPictureInPictureWithError _: any Error) {
        isInPicture = false
        stage.pictureEnded(self)
    }

    func playerViewController(_: AVPlayerViewController, restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        onReturn = completionHandler
        guard !stage.bringBack(self) else { return }
        onReturn = nil
        completionHandler(false)
    }

    /// Back on the screen or closed in the corner: only the first has its screen by now.
    func playerViewControllerDidStopPictureInPicture(_: AVPlayerViewController) {
        isInPicture = false
        stage.pictureEnded(self)
    }
}

extension View {
    /// The player over everything here.
    func playerStage() -> some View { modifier(PlayerCover()) }
}

private struct PlayerCover: ViewModifier {
    @Bindable private var stage = PlayerStage.shared

    func body(content: Content) -> some View {
        content.fullScreenCover(isPresented: $stage.isPresented) {
            if let session = stage.session { PlayerView(session: session).id(session.id) }
        }
    }
}
