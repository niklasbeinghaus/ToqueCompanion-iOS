import Foundation

/// A sentence the phone shows. Either a catalog key (the English sentence, with `%@` for each argument in order,
/// localised by the app into the phone's language), or verbatim text that is shown as it is (robot content such as
/// a recipe title, or a robot message that has no code to map).
public struct UIText: Equatable, Sendable {
    /// The catalog key, or nil for verbatim text.
    public let key: String?
    /// The verbatim text (used only when `key` is nil).
    public let string: String
    /// Values for the `%@` placeholders of `key`, in order.
    public let args: [UIText]

    private init(key: String?, string: String, args: [UIText]) {
        self.key = key
        self.string = string
        self.args = args
    }

    /// A catalog sentence with its arguments.
    public static func text(_ key: String, _ args: UIText...) -> UIText {
        UIText(key: key, string: "", args: args)
    }

    /// Text shown as it is: robot content, never translated by the app.
    public static func verbatim(_ string: String) -> UIText {
        UIText(key: nil, string: string, args: [])
    }
}

/// Turns protocol codes into what the phone says. The robot's prose (`*Label`, `message`, `reason`) is only used
/// for content, or as a quoted fallback for a code this build does not know. Never a bare code, never a status.
public enum RobotText {

    // MARK: Machine link (`machine.link`)

    public static func link(_ code: String) -> UIText {
        switch code {
        case "OFFLINE": .text("Offline")
        case "ARMING": .text("Getting ready")
        case "READY": .text("Robot ready")
        case "LOST": .text("Connection lost")
        default: .text("Unknown state")
        }
    }

    // MARK: Job (`job.kind`, `job.state`, `job.pause`)

    /// The job's kind from its code. `kindLabel` is used only when the code is missing (an older robot).
    public static func jobKind(kind: String, kindLabel: String) -> UIText {
        switch kind {
        case "MANUAL": .text("Manual cooking")
        case "KNEAD": .text("Kneading")
        case "STEAM": .text("Steaming")
        case "TOAST": .text("Toasting")
        default: kindLabel.isEmpty ? .text("Cooking") : .verbatim(kindLabel)
        }
    }

    public static func jobState(_ code: String) -> UIText {
        switch code {
        case "STARTING": .text("Starting")
        case "RUNNING": .text("Running")
        case "STOPPING": .text("Stopping")
        case "PAUSED": .text("Paused")
        case "FINISHED": .text("Finished")
        case "ABORTED": .text("Stopped")
        default: .text("Unknown state")
        }
    }

    /// What a paused job says about its pause, with the time being frozen. `reason` is `job.pause.reason`.
    public static func pausedNote(reason: String) -> UIText {
        switch reason {
        case "USER": .text("Paused by you. The time is frozen.")
        case "LID": .text("Paused: the lid was opened or the bowl removed. The time is frozen.")
        case "SAFETY": .text("Paused by a safety check. The time is frozen.")
        default: .text("Paused. The time is frozen.")
        }
    }

    // MARK: Session (`session.waitingFor`)

    /// The button on the robot's screen that goes to the next step, in the robot's own language. Nil when unknown.
    public static func nextButton(language: String) -> String? {
        switch primaryLanguage(language) {
        case "fr": "Suivant"
        case "de": "Weiter"
        case "en": "Next"
        default: nil
        }
    }

    /// The sentence for what the robot waits for. Nil for `nothing` (a program runs): nothing to ask the cook.
    public static func waiting(_ code: String, language: String) -> UIText? {
        switch code {
        case "nothing", "": nil
        case "weigh": .text("Weigh the next ingredient on the robot.")
        case "hand": handStep(language: language)
        case "launch": .text("Start this machine step on the robot.")
        case "hot_blend": .text("Confirm hot blending on the robot.")
        case "resume": .text("Resume the cooking on the robot.")
        case "finish": .text("The last step is done. Finish on the robot.")
        default: .text("The robot is waiting for you.")
        }
    }

    /// "Press the button to continue" for a hand step, naming the button in the robot's language when it is known.
    public static func pressNextOnRobot(language: String) -> UIText {
        if let button = nextButton(language: language) {
            return .text("Press %@ on the robot to continue.", .verbatim(button))
        }
        return .text("Press the button on the robot's screen to continue.")
    }

    static func handStep(language: String) -> UIText {
        if let button = nextButton(language: language) {
            return .text("Do this step by hand, then press %@ on the robot.", .verbatim(button))
        }
        return .text("Do this step by hand, then press the button on the robot's screen.")
    }

    // MARK: Refusals (`error.code`, `can.*.code`)

    /// The sentence for a refused command, from its code. An unknown code shows the robot's message, quoted.
    public static func refusal(code: String, message: String) -> UIText {
        switch code {
        case "hot_blend": .text("Confirm the hot blend on the robot first.")
        case "heated_speed": .text("Heating needs a lower speed. Lower the speed first.")
        case "temp_range": .text("That temperature is outside the robot's range.")
        case "bowl_removed": .text("The bowl was removed. Put it back on the robot.")
        case "lid_opened": .text("The lid is open. Close it first.")
        case "lid_opened_during_pause": .text("The lid was opened during the pause. Resume on the robot.")
        case "not_paused": .text("The cooking is not paused.")
        case "pause_unknown": .text("The robot does not know this pause. Resume on the robot.")
        case "safety": .text("A safety check stopped the cooking. Check the robot.")
        case "link": .text("The motor base is not ready.")
        case "busy": .text("The robot is busy with another action.")
        case "fault": .text("The robot has a fault. Check it on the robot.")
        case "clock": .text("The robot's clock is not set.")
        case "past": .text("That time has already passed.")
        case "standing_too_long": .text("The food would stand too long before the start.")
        case "late": .text("That start time is too late.")
        case "changed": .text("The cooking changed in the meantime. Check it and try again.")
        case "early": .text("That start time is too early.")
        case "no_schedule": .text("No scheduled start is set.")
        case "read_only": .text("This phone is read-only. The owner can change this on the robot.")
        case "unsupported": .text("The robot does not support this yet. Update Toque on the robot.")
        case "timeout": .text("The robot did not answer in time. Nothing was done.")
        case "no_answer": .text("The robot sent no confirmation. It may have done it: check the robot.")
        case "not_found": .text("The robot no longer knows this item.")
        case "bad_request": .text("The robot rejected the request.")
        default:
            message.isEmpty ? .text("The robot refused this.") : .text("Robot: %@", .verbatim(message))
        }
    }

    /// Why a control is disabled: from `state.can.<command>` (`code`, `reason`). A refused permission with neither
    /// reads as not allowed.
    public static func permission(code: String, reason: String) -> UIText {
        if code.isEmpty && reason.isEmpty { return .text("Not allowed right now") }
        return refusal(code: code, message: reason)
    }

    // MARK: Connection and failures (`ToqueError`)

    /// The sentence for a failure of a call to the robot.
    public static func error(_ error: ToqueError) -> UIText {
        switch error {
        case .http(_, let code, let message): refusal(code: code, message: message)
        case .decoding: .text("The robot sent an answer the app does not understand.")
        case .transport: .text("The robot did not answer.")
        case .robotNotProven: .text("The address does not answer as this robot.")
        case .robotIdMismatch: .text("The address answered as another robot.")
        case .notPaired: .text("This phone is not paired with the robot.")
        case .invalidConfig: .text("The address is not valid.")
        }
    }

    /// The live screen's note while the robot cannot be reached.
    public static func unreachable(_ error: ToqueError) -> UIText {
        switch error {
        case .transport: .text("No answer from the robot. Retrying.")
        case .robotNotProven: .text("The address does not answer as this robot. Retrying.")
        default: .text("Robot unreachable. Retrying.")
        }
    }

    /// The notice on a Live Activity when the command went through but the robot could not be asked again.
    public static func notConfirmed() -> UIText {
        .text("The robot did not confirm. Open Toque to check.")
    }

    /// The notice when the Pause button (Live Activity) did not pause the job.
    public static func pauseFailed(_ error: ToqueError) -> UIText {
        .text("Couldn't pause. %@", Self.error(error))
    }

    // MARK: Helpers

    /// "fr-FR" and "fr_FR" both read as "fr"; empty reads as nothing.
    static func primaryLanguage(_ language: String) -> String {
        language.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? ""
    }
}
