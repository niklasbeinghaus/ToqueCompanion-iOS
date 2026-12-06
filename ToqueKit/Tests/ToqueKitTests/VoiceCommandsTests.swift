import Foundation
import XCTest
@testable import ToqueKit

/// Counter mode: spoken sentence → closed command set, and the state → grounded answer. No microphone involved.
final class VoiceCommandsTests: XCTestCase {

    // MARK: Parsing, one command per language

    func testPauseInEnglishGermanAndFrench() {
        for sentence in ["pause", "Pause", "halt", "pausieren", "pausier", "anhalten", "pause bitte", "arrête", "Arrête !"] {
            XCTAssertEqual(VoiceCommand.parse(sentence), .pause, sentence)
        }
    }

    func testResumeInEnglishGermanAndFrench() {
        for sentence in ["resume", "continue", "weiter", "Weiter bitte", "weitermachen", "fortsetzen", "reprends", "Reprendre"] {
            XCTAssertEqual(VoiceCommand.parse(sentence), .resume, sentence)
        }
    }

    func testStopInEnglishGermanAndFrench() {
        for sentence in ["stop", "Stop!", "stopp", "abbrechen", "abort", "arrêt"] {
            XCTAssertEqual(VoiceCommand.parse(sentence), .stop, sentence)
        }
    }

    func testStatusInEnglishGermanAndFrench() {
        for sentence in ["status", "how is it going", "what's going on", "wie steht's", "was läuft", "quel est l'état", "où en est-ce"] {
            XCTAssertEqual(VoiceCommand.parse(sentence), .status, sentence)
        }
    }

    func testTimeLeftInEnglishGermanAndFrench() {
        for sentence in ["how long", "How much time is left?", "time left", "remaining time", "wie lange", "wie lange noch?",
                         "wie viel Zeit", "combien de temps", "combien de temps reste-t-il ?", "temps restant"] {
            XCTAssertEqual(VoiceCommand.parse(sentence), .timeLeft, sentence)
        }
    }

    func testCurrentStepInEnglishGermanAndFrench() {
        for sentence in ["what step", "which step are we on", "current step", "welcher Schritt", "aktueller Schritt", "quelle étape", "quelle étape est-ce ?"] {
            XCTAssertEqual(VoiceCommand.parse(sentence), .currentStep, sentence)
        }
    }

    func testNextStepInEnglishGermanAndFrench() {
        for sentence in ["what's next", "whats next", "what comes next", "was kommt", "was kommt als Nächstes?", "und danach", "et après", "quoi ensuite"] {
            XCTAssertEqual(VoiceCommand.parse(sentence), .nextStep, sentence)
        }
    }

    func testRepeatInEnglishGermanAndFrench() {
        for sentence in ["repeat", "say that again", "again", "wiederholen", "Wiederhol bitte", "noch mal", "nochmal", "répète", "répète-moi", "redis", "pardon"] {
            XCTAssertEqual(VoiceCommand.parse(sentence), .repeatThat, sentence)
        }
    }

    func testEveryCommandIsReachable() {
        let reached = Set(["pause", "resume", "stop", "status", "how long", "what step", "what's next", "repeat"].map(VoiceCommand.parse))
        XCTAssertEqual(reached, Set(VoiceCommand.allCases.filter { $0 != .nothing }))
    }

    // MARK: Noise and filler

    func testNoiseAndFillerAreTolerated() {
        XCTAssertEqual(VoiceCommand.parse("Hey, Monsieur Cuisine, pause, please!"), .pause)
        XCTAssertEqual(VoiceCommand.parse("  STOP!!  "), .stop)
        XCTAssertEqual(VoiceCommand.parse("Hallo Roboter, bitte pausier."), .pause)
        XCTAssertEqual(VoiceCommand.parse("s'il te plaît, reprends."), .resume)
        XCTAssertEqual(VoiceCommand.parse("OK. How long?"), .timeLeft)
        XCTAssertEqual(VoiceCommand.parse("Wie lange noch, bitte?"), .timeLeft)
    }

    func testGermanAndAccentedWordsMatch() {
        XCTAssertEqual(VoiceCommand.parse("wie lange noch"), .timeLeft)
        XCTAssertEqual(VoiceCommand.parse("weiter"), .resume)
        XCTAssertEqual(VoiceCommand.parse("arrête"), .pause)
        XCTAssertEqual(VoiceCommand.parse("reprends"), .resume)
        XCTAssertEqual(VoiceCommand.parse("ARRÊTE"), .pause)
    }

    // MARK: Ambiguity is nothing

    func testAmbiguousOrUnsafeSentencesAreNothing() {
        XCTAssertEqual(VoiceCommand.parse("stop the timer"), .nothing)
        XCTAssertEqual(VoiceCommand.parse("pause and stop"), .nothing)
        XCTAssertEqual(VoiceCommand.parse("pause stop"), .nothing)
        XCTAssertEqual(VoiceCommand.parse("pause the timer"), .nothing)
        XCTAssertEqual(VoiceCommand.parse("start"), .nothing)
        XCTAssertEqual(VoiceCommand.parse("start the robot"), .nothing)
        XCTAssertEqual(VoiceCommand.parse("skip"), .nothing)
        XCTAssertEqual(VoiceCommand.parse("next"), .nothing)
        XCTAssertEqual(VoiceCommand.parse("next step"), .nothing)
        XCTAssertEqual(VoiceCommand.parse("weiter zum nächsten Schritt"), .nothing)
        XCTAssertEqual(VoiceCommand.parse("encore"), .nothing)
        XCTAssertEqual(VoiceCommand.parse(""), .nothing)
        XCTAssertEqual(VoiceCommand.parse("   ?! "), .nothing)
    }

    // MARK: Answers

    func testRunningJobSaysTheRobotsTimeMinusTheLocalElapsed() throws {
        let syncedAt = Date(timeIntervalSince1970: 1_000)
        let state = cooking(state: "RUNNING", counting: true, remainingMs: 600_000)
        let answer = VoiceAnswer.answer(to: .timeLeft, state: state, now: syncedAt.addingTimeInterval(5), syncedAt: syncedAt)
        XCTAssertEqual(answer, .text("%@ left.", .verbatim("9:55")))
    }

    func testPausedSaysSoAndThatTheTimeIsFrozen() throws {
        let syncedAt = Date(timeIntervalSince1970: 1_000)
        var state = cooking(state: "PAUSED", counting: false, remainingMs: 300_000)
        state.job?.pause = pause(reason: "USER")
        let early = try XCTUnwrap(VoiceAnswer.answer(to: .timeLeft, state: state, now: syncedAt.addingTimeInterval(1), syncedAt: syncedAt))
        let late = try XCTUnwrap(VoiceAnswer.answer(to: .timeLeft, state: state, now: syncedAt.addingTimeInterval(9), syncedAt: syncedAt))
        XCTAssertEqual(early.key, "%@ %@")
        XCTAssertEqual(early.args[0], .text("Paused by you. The time is frozen."))
        XCTAssertEqual(early.args[1], .text("%@ left.", .verbatim("5:00")))
        // Frozen: the same 5:00 nine seconds later, not counted down.
        XCTAssertEqual(late, early)
    }

    func testNoJobSaysNothingIsRunning() {
        let syncedAt = Date(timeIntervalSince1970: 1_000)
        let state = StateWire()
        XCTAssertEqual(VoiceAnswer.answer(to: .timeLeft, state: state, now: syncedAt, syncedAt: syncedAt), .text("Nothing is running."))
        XCTAssertEqual(VoiceAnswer.answer(to: .status, state: state, now: syncedAt, syncedAt: syncedAt), .text("Nothing is running."))
    }

    func testFinishedJobCountsAsNothingRunning() {
        let syncedAt = Date(timeIntervalSince1970: 1_000)
        let state = cooking(state: "FINISHED", counting: false, remainingMs: 0)
        XCTAssertEqual(VoiceAnswer.answer(to: .timeLeft, state: state, now: syncedAt, syncedAt: syncedAt), .text("Nothing is running."))
    }

    func testStaleStateGetsTheStalePrefix() throws {
        let syncedAt = Date(timeIntervalSince1970: 1_000)
        let state = cooking(state: "RUNNING", counting: true, remainingMs: 600_000)
        let stale = try XCTUnwrap(VoiceAnswer.answer(to: .timeLeft, state: state, now: syncedAt.addingTimeInterval(11), syncedAt: syncedAt))
        XCTAssertEqual(stale.key, "Not live: the robot has not answered since %@. %@")
        XCTAssertEqual(stale.args[0], .verbatim(syncedAt.formatted(.dateTime.hour().minute().second())))
        XCTAssertEqual(stale.args[1], .text("%@ left.", .verbatim("9:49")))

        let fresh = VoiceAnswer.answer(to: .timeLeft, state: state, now: syncedAt.addingTimeInterval(10), syncedAt: syncedAt)
        XCTAssertEqual(fresh, .text("%@ left.", .verbatim("9:50")))
    }

    func testStaleFlagAppliesToEveryAnswer() throws {
        let syncedAt = Date(timeIntervalSince1970: 1_000)
        var state = cooking(state: "RUNNING", counting: true, remainingMs: 600_000)
        state.session = session(current: 0, count: 2)
        for command: VoiceCommand in [.status, .currentStep, .nextStep, .repeatThat] {
            let answer = try XCTUnwrap(VoiceAnswer.answer(to: command, state: state, now: syncedAt.addingTimeInterval(30), syncedAt: syncedAt), "\(command)")
            XCTAssertEqual(answer.key, "Not live: the robot has not answered since %@. %@", "\(command)")
        }
    }

    func testNextStepThatIsAHandStepSaysItIsDoneByHand() throws {
        var state = StateWire()
        var session = SessionWire()
        session.stepCount = 2
        session.current = 0
        session.steps = [machineStep(index: 0, text: "Cook the onions"), handStep(index: 1, text: "Add the salt")]
        state.session = session
        let answer = try XCTUnwrap(VoiceAnswer.answer(to: .nextStep, state: state, now: Date(), syncedAt: Date()))
        XCTAssertEqual(answer.key, "%@ %@")
        XCTAssertEqual(answer.args[0], .text("Next step: %@", .verbatim("Add the salt")))
        XCTAssertEqual(answer.args[1], .text("This step is done by hand, then confirmed on the robot."))
    }

    func testNextMachineStepIsItsTextVerbatimWithoutTheHandSentence() throws {
        var state = StateWire()
        var session = SessionWire()
        session.stepCount = 2
        session.current = 0
        session.steps = [handStep(index: 0, text: "Add the salt"), machineStep(index: 1, text: "Knead 2 min")]
        state.session = session
        XCTAssertEqual(VoiceAnswer.answer(to: .nextStep, state: state, now: Date(), syncedAt: Date()),
                       .text("Next step: %@", .verbatim("Knead 2 min")))
    }

    func testCurrentStepNumberIsIndexPlusOne() throws {
        var state = StateWire()
        var session = SessionWire()
        session.stepCount = 5
        session.current = 2
        session.steps = [machineStep(index: 0, text: "a"), machineStep(index: 1, text: "b"), machineStep(index: 2, text: "Whisk the eggs")]
        state.session = session
        let answer = try XCTUnwrap(VoiceAnswer.answer(to: .currentStep, state: state, now: Date(), syncedAt: Date()))
        XCTAssertEqual(answer, .text("Step %@ of %@: %@", .verbatim("3"), .verbatim("5"), .verbatim("Whisk the eggs")))
        XCTAssertEqual(VoiceAnswer.answer(to: .repeatThat, state: state, now: Date(), syncedAt: Date()), answer)
    }

    func testLastStepAndNoRecipe() {
        var state = StateWire()
        XCTAssertEqual(VoiceAnswer.answer(to: .currentStep, state: state, now: Date(), syncedAt: Date()),
                       .text("No recipe is open on the robot."))
        XCTAssertEqual(VoiceAnswer.answer(to: .nextStep, state: state, now: Date(), syncedAt: Date()),
                       .text("No recipe is open on the robot."))
        var session = SessionWire()
        session.stepCount = 1
        session.current = 0
        session.steps = [machineStep(index: 0, text: "only")]
        state.session = session
        XCTAssertEqual(VoiceAnswer.answer(to: .nextStep, state: state, now: Date(), syncedAt: Date()),
                       .text("This is the last step."))
    }

    func testTemperatureOnlyWhenKnownAndAboveZero() throws {
        var state = cooking(state: "RUNNING", counting: true, remainingMs: 600_000)
        state.machine.tempC = 45
        let shown = try XCTUnwrap(VoiceAnswer.answer(to: .status, state: state, now: Date(), syncedAt: Date()))
        XCTAssertTrue(keys(of: shown).contains("Temperature: %@ °C."))

        state.machine.tempC = 0
        XCTAssertFalse(keys(of: VoiceAnswer.answer(to: .status, state: state, now: Date(), syncedAt: Date())!).contains("Temperature: %@ °C."))

        state.machine.tempC = 45
        state.machine.tempKnown = false
        XCTAssertFalse(keys(of: VoiceAnswer.answer(to: .status, state: state, now: Date(), syncedAt: Date())!).contains("Temperature: %@ °C."))
    }

    func testActingCommandsGetNoAnswer() {
        let state = cooking(state: "RUNNING", counting: true, remainingMs: 600_000)
        for command: VoiceCommand in [.pause, .resume, .stop, .nothing] {
            XCTAssertNil(VoiceAnswer.answer(to: command, state: state, now: Date(), syncedAt: Date()), "\(command)")
        }
    }

    func testClockFormatsWithoutUnitWords() {
        XCTAssertEqual(VoiceAnswer.clock(125_000), "2:05")
        XCTAssertEqual(VoiceAnswer.clock(125_400), "2:06")
        XCTAssertEqual(VoiceAnswer.clock(0), "0:00")
        XCTAssertEqual(VoiceAnswer.clock(-5), "0:00")
        XCTAssertEqual(VoiceAnswer.clock(3_729_000), "1:02:09")
    }

    // MARK: Helpers

    private func cooking(state: String, counting: Bool, remainingMs: Int) -> StateWire {
        var s = StateWire()
        var job = JobWire()
        job.kind = "MANUAL"
        job.state = state
        job.counting = counting
        job.remainingMs = remainingMs
        s.job = job
        return s
    }

    private func pause(reason: String) -> PauseWire {
        var p = PauseWire()
        p.reason = reason
        return p
    }

    private func machineStep(index: Int, text: String) -> StepWire {
        var step = StepWire()
        step.index = index
        step.text = text
        step.machine = MachineStepWire()
        return step
    }

    private func handStep(index: Int, text: String) -> StepWire {
        var step = StepWire()
        step.index = index
        step.text = text
        return step
    }

    private func session(current: Int, count: Int) -> SessionWire {
        var session = SessionWire()
        session.stepCount = count
        session.current = current
        session.steps = (0..<count).map { machineStep(index: $0, text: "step \($0)") }
        return session
    }

    /// Every catalog key in a sentence, nested arguments included.
    private func keys(of text: UIText) -> [String] {
        (text.key.map { [$0] } ?? []) + text.args.flatMap(keys(of:))
    }
}
