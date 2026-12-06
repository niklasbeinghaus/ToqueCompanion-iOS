import Foundation

// Pure logic for the phone's live screen and Live Activity. No UI, no ActivityKit: the app maps these values.

/// Job timing anchored on the moment a state reply reached the phone (`syncedAt`), not on the robot's clock:
/// `job.remainingMs` is the robot's value at its own `serverTime`, and the reply's transit is ignored.
public enum JobClock {
    /// Milliseconds left at `now`. Counts down only while RUNNING (`job.counting`); frozen otherwise.
    public static func remainingMs(_ job: JobWire, syncedAt: Date, now: Date) -> Int {
        guard job.counting else { return max(job.remainingMs, 0) }
        let elapsed = max(Int(now.timeIntervalSince(syncedAt) * 1000), 0)
        return max(job.remainingMs - elapsed, 0)
    }

    /// The instant the job ends, while it counts. Nil while paused, starting or stopping.
    public static func endsAt(_ job: JobWire, syncedAt: Date) -> Date? {
        guard job.counting else { return nil }
        return syncedAt.addingTimeInterval(Double(max(job.remainingMs, 0)) / 1000)
    }
}

/// The values a Live Activity and the live screen show for the job in progress.
public struct JobActivity: Equatable, Sendable {
    /// Job states that keep an activity alive. FINISHED and ABORTED end it.
    static let activeStates: Set<String> = ["STARTING", "RUNNING", "STOPPING", "PAUSED"]

    /// The job's kind, in the app's words from its code (`job.kind`); the robot's label only for an unknown kind.
    public var kind: UIText
    public var stepLabel: String
    /// The job's state word from the robot: STARTING, RUNNING, STOPPING or PAUSED.
    public var state: String
    public var syncedAt: Date
    public var remainingMsAtSync: Int
    /// Nil while the job does not count (paused).
    public var endsAt: Date?
    public var tempC: Int
    public var targetTempC: Int
    public var speed: Int
    public var weightG: Int?

    public var isPaused: Bool { state == "PAUSED" }

    /// The activity values for the job in `state`, or nil when no job is in progress.
    public static func from(_ state: StateWire, syncedAt: Date) -> JobActivity? {
        guard let job = state.job, activeStates.contains(job.state) else { return nil }
        return JobActivity(
            kind: RobotText.jobKind(kind: job.kind, kindLabel: job.kindLabel),
            stepLabel: job.label,
            state: job.state,
            syncedAt: syncedAt,
            remainingMsAtSync: max(job.remainingMs, 0),
            endsAt: JobClock.endsAt(job, syncedAt: syncedAt),
            tempC: state.machine.tempC,
            targetTempC: state.machine.targetTempC,
            speed: job.speed,
            weightG: state.machine.weightValid ? state.machine.weightG : nil
        )
    }
}

/// What the Live Activity has to do after a state update.
public enum ActivityAction: Equatable, Sendable {
    case start, update, end, none
}

public enum ActivityRules {
    /// Start when a job runs and no activity shows it; update while both exist; end when the job is over.
    public static func action(current: JobActivity?, hasLiveActivity: Bool) -> ActivityAction {
        switch (current, hasLiveActivity) {
        case (.some, false): return .start
        case (.some, true): return .update
        case (.none, true): return .end
        case (.none, false): return .none
        }
    }
}

/// One control of the live screen: enabled, or disabled with the reason in words.
public enum ControlKind: Sendable, CaseIterable {
    case pause, resume, stop, ready
}

public struct ControlStatus: Equatable, Sendable {
    public let enabled: Bool
    /// Why it is disabled. Nil when enabled.
    public let reason: UIText?

    public init(enabled: Bool, reason: UIText? = nil) {
        self.enabled = enabled
        self.reason = reason
    }
}

public enum Controls {
    /// Gated by `state.can` (the robot re-checks on every command). A missing or refused permission disables it.
    public static func status(_ kind: ControlKind, in state: StateWire?) -> ControlStatus {
        guard let state else { return ControlStatus(enabled: false, reason: .text("No state from the robot yet")) }
        switch kind {
        case .pause: return gate(state.can.pause)
        case .resume: return gate(state.can.resume)
        case .stop: return gate(state.can.stop)
        case .ready:
            // Protocol 1 has no phone command for a hand step: the robot's next button is pressed on the robot.
            return ControlStatus(enabled: false, reason: RobotText.pressNextOnRobot(language: state.robot.language))
        }
    }

    static func gate(_ permission: Permission) -> ControlStatus {
        if permission.allowed { return ControlStatus(enabled: true) }
        return ControlStatus(enabled: false, reason: RobotText.permission(code: permission.code, reason: permission.reason))
    }
}
