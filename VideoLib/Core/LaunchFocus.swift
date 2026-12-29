import SwiftUI

/// At launch the page isn't there yet, the system gives the focus to the menu, and the menu opens over Home. The first
/// thing on the page that can have the focus takes it, for a few seconds only: later the menu was opened by hand.
@MainActor
enum LaunchFocus {
    private static let end = Date.now.addingTimeInterval(8)
    private static var isTaken = false

    /// - Parameter isLast: what the page was waiting for is here. A placeholder leaves its turn to that.
    static func take(isLast: Bool, isThere: () -> Bool, focus: () -> Void) async {
        guard !isTaken, Date.now < end else { return }
        if isLast { isTaken = true }
        // Asked for before the page is on the screen, it's refused.
        for _ in 0 ..< 10 where !isThere() {
            focus()
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled else { return }
        }
    }
}

extension View {
    /// Takes the focus from the menu at launch (see `LaunchFocus`). For something that can have it.
    func launchFocus(isLast: Bool = true) -> some View { modifier(TakesLaunchFocus(isLast: isLast)) }
}

private struct TakesLaunchFocus: ViewModifier {
    let isLast: Bool

    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        content
            .focused($isFocused)
            .task { await LaunchFocus.take(isLast: isLast, isThere: { isFocused }, focus: { isFocused = true }) }
    }
}
