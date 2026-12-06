import ActivityKit
import Foundation
import ToqueKit

/// The Live Activity of a job. Fixed for its lifetime: the robot's name. Everything that changes (the end date
/// after a pause or resume, the temperature, the robot's prompt) travels in `ContentState`.
public struct ToqueActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable, Sendable {
        /// The recipe or session title, when the robot has one. Preferred as the card's one label.
        public var title: String?
        public var kindLabel: String
        public var stepLabel: String
        /// STARTING, RUNNING, STOPPING or PAUSED.
        public var state: String
        /// Phone time of the sync the countdown is anchored on.
        public var syncedAt: Date
        public var remainingSecondsAtSync: Int
        /// Nil while paused: the system countdown is then not running.
        public var endsAt: Date?
        public var tempC: Int
        /// False while the robot has no real measurement: `tempC` is then not shown as a fact.
        public var tempKnown: Bool
        public var targetTempC: Int
        public var speed: Int
        /// Nil unless the scale gives a valid weighing.
        public var weightG: Int?
        /// What the robot waits for, in the phone's language. Nil when it asks nothing.
        public var prompt: String?
        /// USER, LID, SAFETY, or empty when the job is not paused.
        public var pauseReason: String
        /// The robot allows Pause / Resume right now. A button is only shown when it does.
        public var canPause: Bool
        public var canResume: Bool
        /// Set when the Pause or Resume button was refused; shown until the next sync.
        public var notice: String?

        /// `unlocked` is `CommandEntitlement.isUnlocked()`: while locked the card offers no Pause or Resume at all.
        public init(_ values: JobActivity, wire: StateWire, unlocked: Bool, notice: String? = nil) {
            title = Self.nonEmpty(wire.session?.title)
            kindLabel = values.kind.localized
            stepLabel = values.stepLabel
            state = values.state
            syncedAt = values.syncedAt
            remainingSecondsAtSync = values.remainingMsAtSync / 1000
            endsAt = values.endsAt
            tempC = values.tempC
            tempKnown = wire.machine.tempKnown
            targetTempC = values.targetTempC
            speed = values.speed
            weightG = values.weightG
            prompt = RobotText.waiting(wire.session?.waitingFor ?? "nothing", language: wire.robot.language)?.localized
            pauseReason = wire.job?.pause?.reason ?? ""
            canPause = unlocked && wire.can.pause.allowed
            canResume = unlocked && wire.can.resume.allowed
            self.notice = notice
        }

        private static func nonEmpty(_ text: String?) -> String? {
            guard let text, !text.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
            return text
        }

        public var stateWord: String {
            RobotText.jobState(state).localized
        }
    }

    public var robotName: String

    public init(robotName: String) {
        self.robotName = robotName
    }
}
