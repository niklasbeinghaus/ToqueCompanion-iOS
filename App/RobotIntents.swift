import AppIntents
import Foundation
import ToqueKit

// Hands-free control through App Intents (Siri, Shortcuts, Action button). Compiled into the app only: the widget
// does not need them, and AppShortcutsProvider must exist once. There is deliberately no start intent: nothing here
// starts a motor.
//
// Every intent answers with a spoken sentence and never throws, so Siri reads a failure aloud instead of showing
// an error alert or staying silent.

/// Runs one call to the paired robot with a deadline, and turns every outcome into a sentence.
enum RobotIntentRunner {
    /// A LAN round trip is sub-second when the robot is reachable. Past this, the intent gives up.
    static let deadline: Duration = .seconds(4)

    /// `action` builds its client from the config and returns the sentence to say on success.
    static func say(_ action: @escaping @Sendable (ToqueClient) async throws -> String) async -> String {
        guard let pairing = PairingStore.load() else {
            return UIText.text("This phone is not paired with a robot.").localized
        }
        let config = pairing.config
        do {
            return try await withDeadline { try await action(ToqueClient(config: config)) }
        } catch let error as ToqueError {
            return RobotText.error(error).localized
        } catch {
            return RobotText.error(.transport(error.localizedDescription)).localized
        }
    }

    /// A command the phone sends to the robot. Locked, nothing is sent and the answer says so.
    static func command(_ action: @escaping @Sendable (ToqueClient) async throws -> String) async -> String {
        guard await CommandEntitlement.isUnlocked() else { return CommandEntitlement.lockedSentence }
        return await say(action)
    }

    /// The call races a sleep. The loser is cancelled; a timeout reads as an unanswered robot.
    private static func withDeadline(_ operation: @escaping @Sendable () async throws -> String) async throws -> String {
        try await withThrowingTaskGroup(of: String.self) { group in
            group.addTask { try await operation() }
            group.addTask { () async throws -> String in
                try await Task.sleep(for: deadline)
                throw ToqueError.transport("timeout")
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else { throw ToqueError.transport("no answer") }
            return first
        }
    }

    /// "Manual cooking: Running. 4 min left. The temperature is 60 °C. The robot is waiting for you."
    static func statusSentence(_ state: StateWire) -> String {
        var parts: [String] = []
        if let job = state.job, JobActivity.from(state, syncedAt: Date()) != nil {
            let seconds = Double(max(job.remainingMs, 0)) / 1000
            let time = Duration.seconds(seconds).formatted(
                .units(allowed: [.hours, .minutes, .seconds], width: .wide, maximumUnitCount: 2))
            parts.append(UIText.text("%@: %@. %@ left.",
                                     RobotText.jobKind(kind: job.kind, kindLabel: job.kindLabel),
                                     RobotText.jobState(job.state),
                                     .verbatim(time)).localized)
        } else {
            parts.append(UIText.text("Nothing is running on the robot.").localized)
        }
        if state.machine.tempKnown, state.machine.tempC > 0 {
            parts.append(UIText.text("The temperature is %@ °C.", .verbatim(String(state.machine.tempC))).localized)
        }
        if let session = state.session,
           let waiting = RobotText.waiting(session.waitingFor, language: state.robot.language) {
            parts.append(waiting.localized)
        }
        return parts.joined(separator: " ")
    }
}

struct PauseRobot: AppIntent {
    static let title: LocalizedStringResource = "Pause the robot"
    static let description = IntentDescription("Pauses the cooking on your Toque robot.")
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let sentence = await RobotIntentRunner.command { client in
            _ = try await client.pause()
            return UIText.text("Robot paused.").localized
        }
        return .result(dialog: IntentDialog(stringLiteral: sentence))
    }
}

struct ResumeRobot: AppIntent {
    static let title: LocalizedStringResource = "Resume the robot"
    static let description = IntentDescription("Resumes the paused cooking on your Toque robot.")
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let sentence = await RobotIntentRunner.command { client in
            _ = try await client.resume()
            return UIText.text("Robot resumed.").localized
        }
        return .result(dialog: IntentDialog(stringLiteral: sentence))
    }
}

struct StopRobot: AppIntent {
    static let title: LocalizedStringResource = "Stop the robot"
    static let description = IntentDescription("Stops the cooking on your Toque robot.")
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let sentence = await RobotIntentRunner.command { client in
            _ = try await client.stop()
            return UIText.text("Robot stopped.").localized
        }
        return .result(dialog: IntentDialog(stringLiteral: sentence))
    }
}

/// Read-only: fetches the state and says what runs, the time left, the temperature and whether the robot waits.
struct RobotStatus: AppIntent {
    static let title: LocalizedStringResource = "Time left on the robot"
    static let description = IntentDescription("Says what the Toque robot is doing and how long is left.")
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let sentence = await RobotIntentRunner.say { client in
            RobotIntentRunner.statusSentence(try await client.state())
        }
        return .result(dialog: IntentDialog(stringLiteral: sentence))
    }
}

struct ToqueShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: PauseRobot(),
            phrases: [
                "Pause the robot in \(.applicationName)",
                "Pause cooking in \(.applicationName)",
            ],
            shortTitle: "Pause the robot",
            systemImageName: "pause.circle"
        )
        AppShortcut(
            intent: ResumeRobot(),
            phrases: [
                "Resume the robot in \(.applicationName)",
                "Resume cooking in \(.applicationName)",
            ],
            shortTitle: "Resume the robot",
            systemImageName: "play.circle"
        )
        AppShortcut(
            intent: StopRobot(),
            phrases: [
                "Stop the robot in \(.applicationName)",
                "Stop cooking in \(.applicationName)",
            ],
            shortTitle: "Stop the robot",
            systemImageName: "stop.circle"
        )
        AppShortcut(
            intent: RobotStatus(),
            phrases: [
                "How long left on the robot in \(.applicationName)",
                "Robot status in \(.applicationName)",
            ],
            shortTitle: "Time left on the robot",
            systemImageName: "timer"
        )
    }
}
