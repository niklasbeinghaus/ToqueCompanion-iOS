import XCTest
@testable import ToqueKit

/// The mapping from protocol codes to what the phone says.
final class RobotTextTests: XCTestCase {

    func testEveryLinkCodeHasASentence() {
        for code in ["OFFLINE", "ARMING", "READY", "LOST"] {
            XCTAssertNotNil(RobotText.link(code).key, code)
        }
        XCTAssertEqual(RobotText.link("READY"), .text("Robot ready"))
    }

    func testLinkNeverUsesTheRobotsWords() {
        // The robot's label is German here ("Bereit"); the phone must not show it.
        XCTAssertEqual(RobotText.link("READY"), .text("Robot ready"))
        XCTAssertEqual(RobotText.link("ODD"), .text("Unknown state"))
    }

    func testJobKindFromCodeNotFromLabel() {
        XCTAssertEqual(RobotText.jobKind(kind: "MANUAL", kindLabel: "Cuisson manuelle"), .text("Manual cooking"))
        XCTAssertEqual(RobotText.jobKind(kind: "KNEAD", kindLabel: "Pétrir"), .text("Kneading"))
        XCTAssertEqual(RobotText.jobKind(kind: "STEAM", kindLabel: "Vapeur"), .text("Steaming"))
        XCTAssertEqual(RobotText.jobKind(kind: "TOAST", kindLabel: "Rissoler"), .text("Toasting"))
    }

    func testJobKindFallsBackToTheRobotLabelOnlyWhenTheCodeIsMissing() {
        XCTAssertEqual(RobotText.jobKind(kind: "", kindLabel: "Nettoyage"), .verbatim("Nettoyage"))
        XCTAssertEqual(RobotText.jobKind(kind: "", kindLabel: ""), .text("Cooking"))
        XCTAssertEqual(RobotText.jobKind(kind: "FUTURE", kindLabel: "Neu"), .verbatim("Neu"))
    }

    func testEveryJobStateHasASentence() {
        let expected: [(String, String)] = [
            ("STARTING", "Starting"), ("RUNNING", "Running"), ("STOPPING", "Stopping"),
            ("PAUSED", "Paused"), ("FINISHED", "Finished"), ("ABORTED", "Stopped"),
        ]
        for (code, key) in expected {
            XCTAssertEqual(RobotText.jobState(code), .text(key), code)
        }
        XCTAssertEqual(RobotText.jobState("WHAT"), .text("Unknown state"))
    }

    func testPausedNoteNamesTheReasonAndNeverTheRobotLabel() {
        XCTAssertEqual(RobotText.pausedNote(reason: "USER"), .text("Paused by you. The time is frozen."))
        XCTAssertEqual(RobotText.pausedNote(reason: "LID"),
                       .text("Paused: the lid was opened or the bowl removed. The time is frozen."))
        XCTAssertEqual(RobotText.pausedNote(reason: "SAFETY"), .text("Paused by a safety check. The time is frozen."))
        XCTAssertEqual(RobotText.pausedNote(reason: ""), .text("Paused. The time is frozen."))
    }

    func testWaitingForNothingAsksNothing() {
        XCTAssertNil(RobotText.waiting("nothing", language: "fr"))
        XCTAssertNil(RobotText.waiting("", language: "fr"))
    }

    func testEveryWaitingCodeHasASentence() {
        for code in ["weigh", "hand", "launch", "hot_blend", "resume", "finish", "something_new"] {
            XCTAssertNotNil(RobotText.waiting(code, language: "de")?.key, code)
        }
    }

    func testTheRobotsNextButtonIsNamedInItsOwnLanguage() {
        XCTAssertEqual(RobotText.waiting("hand", language: "fr"),
                       .text("Do this step by hand, then press %@ on the robot.", .verbatim("Suivant")))
        XCTAssertEqual(RobotText.waiting("hand", language: "de"),
                       .text("Do this step by hand, then press %@ on the robot.", .verbatim("Weiter")))
        XCTAssertEqual(RobotText.waiting("hand", language: "en"),
                       .text("Do this step by hand, then press %@ on the robot.", .verbatim("Next")))
        XCTAssertEqual(RobotText.waiting("hand", language: "de-DE"),
                       .text("Do this step by hand, then press %@ on the robot.", .verbatim("Weiter")))
    }

    func testAnUnknownRobotLanguageGetsANeutralPhraseNotAFrenchButton() {
        XCTAssertEqual(RobotText.waiting("hand", language: "it"),
                       .text("Do this step by hand, then press the button on the robot's screen."))
        XCTAssertEqual(RobotText.waiting("hand", language: ""),
                       .text("Do this step by hand, then press the button on the robot's screen."))
        XCTAssertEqual(RobotText.pressNextOnRobot(language: "nl"),
                       .text("Press the button on the robot's screen to continue."))
        XCTAssertNil(RobotText.nextButton(language: "xx"))
    }

    func testEveryKnownRefusalCodeHasASentenceOfItsOwn() {
        let codes = [
            "hot_blend", "heated_speed", "temp_range", "bowl_removed", "lid_opened", "lid_opened_during_pause",
            "not_paused", "pause_unknown", "safety", "link", "busy", "fault", "clock", "past", "standing_too_long",
            "late", "changed", "early", "no_schedule", "read_only", "unsupported", "timeout", "no_answer",
            "not_found", "bad_request",
        ]
        for code in codes {
            let text = RobotText.refusal(code: code, message: "Message du robot")
            XCTAssertNotNil(text.key, code)
            XCTAssertFalse(text.key?.isEmpty ?? true, code)
            XCTAssertNotEqual(text.key, "Robot: %@", "\(code) must not fall back")
            XCTAssertNotEqual(text.key, "The robot refused this.", "\(code) must not fall back")
        }
    }

    func testHotBlendRefusalIsASentence() {
        XCTAssertEqual(RobotText.refusal(code: "hot_blend", message: "Confirmez le mixage"),
                       .text("Confirm the hot blend on the robot first."))
    }

    func testUnknownCodeQuotesTheRobotMessage() {
        XCTAssertEqual(RobotText.refusal(code: "brand_new", message: "Nouveau refus"),
                       .text("Robot: %@", .verbatim("Nouveau refus")))
    }

    func testUnknownCodeWithoutMessageNeverShowsTheCode() {
        XCTAssertEqual(RobotText.refusal(code: "http_500", message: ""), .text("The robot refused this."))
        XCTAssertEqual(RobotText.refusal(code: "", message: ""), .text("The robot refused this."))
    }

    func testPermissionReasonFromCodeAndNeverBareMessage() {
        XCTAssertEqual(RobotText.permission(code: "not_paused", reason: "Le programme n'est pas en pause"),
                       .text("The cooking is not paused."))
        XCTAssertEqual(RobotText.permission(code: "", reason: ""), .text("Not allowed right now"))
        XCTAssertEqual(RobotText.permission(code: "", reason: "Aucune recette"), .text("Robot: %@", .verbatim("Aucune recette")))
    }

    func testEveryErrorCaseHasASentence() {
        let errors: [ToqueError] = [
            .http(status: 409, code: "busy", message: ""), .decoding("x"), .transport("x"), .robotNotProven,
            .robotIdMismatch, .notPaired, .invalidConfig,
        ]
        for error in errors {
            XCTAssertFalse(RobotText.error(error).key?.isEmpty ?? true, "\(error)")
        }
    }

    func testHttpErrorsGoThroughTheRefusalMap() {
        XCTAssertEqual(RobotText.error(.http(status: 409, code: "hot_blend", message: "")),
                       .text("Confirm the hot blend on the robot first."))
        XCTAssertEqual(RobotText.error(.http(status: 409, code: "http_409", message: "")),
                       .text("The robot refused this."))
    }

    func testUnreachableSaysItIsRetrying() {
        XCTAssertEqual(RobotText.unreachable(.transport("timeout")), .text("No answer from the robot. Retrying."))
        XCTAssertEqual(RobotText.unreachable(.robotNotProven),
                       .text("The address does not answer as this robot. Retrying."))
        XCTAssertEqual(RobotText.unreachable(.decoding("x")), .text("Robot unreachable. Retrying."))
    }

    func testPauseFailureIsAnswerInTheUsersWords() {
        XCTAssertEqual(RobotText.pauseFailed(.transport("x")),
                       .text("Couldn't pause. %@", .text("The robot did not answer.")))
        XCTAssertEqual(RobotText.pauseFailed(.notPaired),
                       .text("Couldn't pause. %@", .text("This phone is not paired with the robot.")))
        XCTAssertEqual(RobotText.pauseFailed(.http(status: 409, code: "not_paused", message: "")),
                       .text("Couldn't pause. %@", .text("The cooking is not paused.")))
    }

    func testFreeFormContentPassesThroughVerbatim() {
        XCTAssertEqual(UIText.verbatim("Velouté de potimarron").string, "Velouté de potimarron")
        XCTAssertNil(UIText.verbatim("Velouté de potimarron").key)
    }

    func testControlReasonsAreSentences() {
        let state = try? JSONDecoder().decode(StateWire.self, from: Data(#"{"robot":{"language":"de"},"can":{"stop":{"allowed":false}}}"#.utf8))
        XCTAssertEqual(Controls.status(.ready, in: state).reason,
                       .text("Press %@ on the robot to continue.", .verbatim("Weiter")))
        XCTAssertEqual(Controls.status(.stop, in: state).reason, .text("Not allowed right now"))
    }
}
