import Foundation
import ToqueKit

// SCREENSHOT-ONLY. Opens the demo cook at a fixed state, so App Store screenshots can be captured without tapping:
//   -demoPhase <running|paused|waiting|finished>   and optionally   -demoElapsed <seconds>
// Only a launch argument turns this on: no UI reaches it, and a normal launch (no `-demoPhase`) gets nil and changes
// nothing. It runs only when nothing is paired, like the demo itself. The demo stays marked as a demo.
enum ScreenshotDemo {
    enum Phase: String {
        case running, paused, waiting, finished

        /// Cook seconds that this phase can show faithfully on DemoCook's timeline.
        /// Machine steps are 0..<60 and 120..<180; the hand step is 60..<120; finished is 180 and after.
        func accepts(_ seconds: Double) -> Bool {
            switch self {
            case .running, .paused: (0..<60).contains(seconds) || (120..<180).contains(seconds)
            case .waiting: (60..<120).contains(seconds)
            case .finished: seconds >= 180
            }
        }

        var defaultElapsed: Double {
            switch self {
            case .running, .paused: 20
            case .waiting: 60
            case .finished: 180
            }
        }
    }

    /// The demo clock for the requested phase, or nil when the arguments do not ask for one.
    /// An `-demoElapsed` that the phase cannot show is ignored, and the phase's default is used instead.
    static func clock(now: Date = Date(), arguments: [String] = ProcessInfo.processInfo.arguments) -> DemoCook.Clock? {
        guard let raw = value(after: "-demoPhase", in: arguments), let phase = Phase(rawValue: raw) else { return nil }
        let requested = value(after: "-demoElapsed", in: arguments).flatMap(Double.init)
        let elapsed: Double = {
            if let requested, phase.accepts(requested) { return requested }
            return phase.defaultElapsed
        }()
        var clock = DemoCook.Clock(startedAt: now.addingTimeInterval(-elapsed))
        if phase == .paused { clock.pause(at: now) }
        return clock
    }

    private static func value(after flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
        let next = arguments[index + 1]
        return next.hasPrefix("-") ? nil : next
    }
}
