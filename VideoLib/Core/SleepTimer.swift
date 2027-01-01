import Foundation

/// The player's sleep timer: stops after so many minutes of playback, or once the episode ends. It counts anew after a pause:
/// whoever pressed the button isn't asleep. On its own (Foundation only) so scripts/tests can check it.
struct SleepTimer: Equatable, Sendable {
    enum Choice: Hashable, Sendable {
        case minutes(Int)
        case endOfEpisode

        var title: String {
            switch self {
            case .minutes(60): "1 час"
            case let .minutes(minutes): "\(minutes) минут"
            case .endOfEpisode: "До конца серии"
            }
        }
    }

    /// nil: it's off.
    private(set) var choice: Choice?
    /// Seconds of playback left.
    private var left = 0.0

    /// A film has no next episode to stop before.
    static func choices(isSeries: Bool) -> [Choice] {
        [15, 30, 45, 60].map(Choice.minutes) + (isSeries ? [.endOfEpisode] : [])
    }

    mutating func choose(_ choice: Choice?) {
        self.choice = choice
        restart()
    }

    mutating func restart() {
        if case let .minutes(minutes) = choice { left = Double(minutes) * 60 }
    }

    /// Whether the time is up after these seconds more; the count then starts again, for when it's played on.
    mutating func played(_ seconds: Double) -> Bool {
        guard case .minutes = choice else { return false }
        left -= seconds
        guard left <= 0 else { return false }
        restart()
        return true
    }
}
