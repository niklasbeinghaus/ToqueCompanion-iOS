import XCTest
@testable import ToqueKit

final class NudgePlannerTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000)

    private func step(_ index: Int, seconds: Int?, text: String, extra: String = "") -> String {
        let machine = seconds.map { #","machine":{"program":"manuel","seconds":\#($0)}"# } ?? ""
        return #"{"index":\#(index),"text":"\#(text)"\#(machine)\#(extra)}"#
    }

    private func state(
        steps: [String], current: Int = 0, link: String = "READY",
        job: String = #"{"kind":"MANUAL","label":"x","state":"RUNNING","counting":true,"remainingMs":60000}"#,
        session: Bool = true
    ) throws -> StateWire {
        let sessionJSON = session ? #","session":{"current":\#(current),"steps":[\#(steps.joined(separator: ","))]}"# : ""
        let json = #"{"protocol":1,"revision":3,"serverTime":1000,"machine":{"link":"\#(link)"},"job":\#(job)\#(sessionJSON)}"#
        return try JSONDecoder().decode(StateWire.self, from: Data(json.utf8))
    }

    /// 60 s, 180 s, 30 s machine steps, then a hand step.
    private func chained() -> [String] {
        [step(0, seconds: 60, text: "Mix."), step(1, seconds: 180, text: "Cook."),
         step(2, seconds: 30, text: "Blend."), step(3, seconds: nil, text: "Taste.")]
    }

    func testChainedMachineStepsLandAtAbsoluteTimes() throws {
        let plan = NudgePlanner.plan(try state(steps: chained()), syncedAt: t0, now: t0, previous: nil)
        // Step 0 ends at the job end, so it is folded into the job-end nudge.
        XCTAssertEqual(plan.nudges.map(\.key), ["nudge-job-end", "nudge-1", "nudge-2"])
        XCTAssertEqual(plan.nudges.map { $0.fireAt.timeIntervalSince1970 }, [1060, 1240, 1270])
        XCTAssertEqual(plan.nudges[1].body, .verbatim("Blend."))
        XCTAssertEqual(plan.nudges[2].body, .verbatim("Taste."))
        XCTAssertEqual(plan.anchor, NudgeAnchor(stepIndex: 0, syncedAt: t0, remainingMs: 60_000))
    }

    func testHandStepEndsThePredictionAndIsNotNudged() throws {
        let steps = [step(0, seconds: 60, text: "Mix."), step(1, seconds: nil, text: "Taste."),
                     step(2, seconds: 30, text: "Blend.")]
        let plan = NudgePlanner.plan(try state(steps: steps), syncedAt: t0, now: t0, previous: nil)
        // The step before the hand step ends at the job end: only the job end is kept, and it names the hand step.
        XCTAssertEqual(plan.nudges.map(\.key), ["nudge-job-end"])
        XCTAssertEqual(plan.nudges[0].title, .text("The program is finished"))
        XCTAssertEqual(plan.nudges[0].body, .verbatim("Taste."))
    }

    func testCapKeepsTwelveNearest() throws {
        let steps = (0..<15).map { step($0, seconds: 10, text: "s\($0)") }
        let plan = NudgePlanner.plan(
            try state(steps: steps, job: #"{"kind":"MANUAL","state":"RUNNING","counting":true,"remainingMs":10000}"#),
            syncedAt: t0, now: t0, previous: nil)
        XCTAssertEqual(plan.nudges.count, NudgePlanner.maxNudges)
        XCTAssertEqual(plan.nudges.map(\.fireAt), plan.nudges.map(\.fireAt).sorted())
        // Job end plus steps 1...11 (step 0 coincides with the job end): the 12th is at 120 s.
        XCTAssertEqual(plan.nudges.last?.fireAt.timeIntervalSince1970, 1120)
    }

    func testSecondSyncOnSameStepKeepsIdenticalDates() throws {
        let first = NudgePlanner.plan(try state(steps: chained()), syncedAt: t0, now: t0, previous: nil)
        let later = try state(steps: chained(),
                              job: #"{"kind":"MANUAL","state":"RUNNING","counting":true,"remainingMs":40000}"#)
        let second = NudgePlanner.plan(later, syncedAt: t0.addingTimeInterval(20), now: t0.addingTimeInterval(20),
                                       previous: first.anchor)
        XCTAssertEqual(second, first)
        XCTAssertEqual(NudgePlanner.reconcile(previous: first.anchor, state: later,
                                              syncedAt: t0.addingTimeInterval(20), now: t0.addingTimeInterval(20)), .keep)
    }

    func testAdvancingToNextStepReanchorsAndReplaces() throws {
        let first = NudgePlanner.plan(try state(steps: chained()), syncedAt: t0, now: t0, previous: nil)
        let t1 = t0.addingTimeInterval(65)
        let next = try state(steps: chained(), current: 1,
                             job: #"{"kind":"MANUAL","state":"RUNNING","counting":true,"remainingMs":180000}"#)
        XCTAssertEqual(NudgePlanner.reconcile(previous: first.anchor, state: next, syncedAt: t1, now: t1), .replace)
        let plan = NudgePlanner.plan(next, syncedAt: t1, now: t1, previous: first.anchor)
        XCTAssertEqual(plan.anchor?.stepIndex, 1)
        XCTAssertEqual(plan.nudges.first { $0.key == "nudge-job-end" }?.fireAt.timeIntervalSince1970, 1245)
        XCTAssertNil(plan.nudges.first { $0.key == "nudge-1" }) // coincides with the job end
        XCTAssertEqual(plan.nudges.map(\.key), ["nudge-job-end", "nudge-2"])
        XCTAssertNil(plan.nudges.first { $0.key == "nudge-0" })
    }

    func testPausedJobHasNoNudgesAndCancels() throws {
        let paused = try state(steps: chained(),
                               job: #"{"kind":"MANUAL","state":"PAUSED","counting":false,"remainingMs":30000}"#)
        let plan = NudgePlanner.plan(paused, syncedAt: t0, now: t0, previous: nil)
        XCTAssertEqual(plan, NudgePlan(anchor: nil, nudges: []))
        XCTAssertEqual(NudgePlanner.reconcile(previous: NudgeAnchor(stepIndex: 0, syncedAt: t0, remainingMs: 60_000),
                                              state: paused, syncedAt: t0, now: t0), .cancel)
    }

    func testLinkNotReadyHasNoPlan() throws {
        let armed = try state(steps: chained(), link: "ARMING")
        XCTAssertEqual(NudgePlanner.plan(armed, syncedAt: t0, now: t0, previous: nil).nudges, [])
        XCTAssertEqual(NudgePlanner.reconcile(previous: nil, state: armed, syncedAt: t0, now: t0), .cancel)
    }

    func testUnknownDurationsGiveOnlyTheJobEnd() throws {
        let steps = [step(0, seconds: 0, text: "A."), step(1, seconds: 0, text: "B.")]
        let plan = NudgePlanner.plan(try state(steps: steps), syncedAt: t0, now: t0, previous: nil)
        XCTAssertEqual(plan.nudges.map(\.key), ["nudge-job-end"])
    }

    func testNoSessionOrHandCurrentHasNoPlan() throws {
        XCTAssertEqual(NudgePlanner.plan(try state(steps: chained(), session: false),
                                         syncedAt: t0, now: t0, previous: nil), NudgePlan(anchor: nil, nudges: []))
        XCTAssertEqual(NudgePlanner.plan(try state(steps: chained(), current: 3),
                                         syncedAt: t0, now: t0, previous: nil), NudgePlan(anchor: nil, nudges: []))
    }

    func testJobEndIsSyncPlusRemaining() throws {
        let s = try state(steps: [step(0, seconds: 60, text: "Mix.")],
                          job: #"{"kind":"MANUAL","state":"RUNNING","counting":true,"remainingMs":42500}"#)
        let plan = NudgePlanner.plan(s, syncedAt: t0, now: t0, previous: nil)
        XCTAssertEqual(plan.nudges.first { $0.kind == .jobEnd }?.fireAt, t0.addingTimeInterval(42.5))
    }

    func testKeysAreStableAndUnique() throws {
        let a = NudgePlanner.plan(try state(steps: chained()), syncedAt: t0, now: t0, previous: nil)
        let b = NudgePlanner.plan(try state(steps: chained()), syncedAt: t0.addingTimeInterval(5),
                                  now: t0.addingTimeInterval(5), previous: nil)
        XCTAssertEqual(a.nudges.map(\.key), b.nudges.map(\.key))
        XCTAssertEqual(Set(a.nudges.map(\.key)).count, a.nudges.count)
    }

    func testNoFireDateInThePast() throws {
        let now = t0.addingTimeInterval(100)
        let plan = NudgePlanner.plan(try state(steps: chained()), syncedAt: t0, now: now, previous: nil)
        XCTAssertFalse(plan.nudges.isEmpty)
        XCTAssertTrue(plan.nudges.allSatisfy { $0.fireAt > now })
        XCTAssertEqual(plan.nudges.first { $0.key == "nudge-1" }?.fireAt.timeIntervalSince1970, 1240)
        XCTAssertNil(plan.nudges.first { $0.key == "nudge-0" })
        XCTAssertTrue(plan.nudges.allSatisfy { $0.fireAt >= t0 })
    }

    func testNonCoincidentStepEndKeepsBothJobEndAndStep() throws {
        let steps = [step(0, seconds: 60, text: "Mix."), step(1, seconds: 180, text: "Cook."), step(2, seconds: nil, text: "Taste.")]
        let plan = NudgePlanner.plan(try state(steps: steps), syncedAt: t0, now: t0, previous: nil)
        XCTAssertEqual(plan.nudges.map(\.key), ["nudge-job-end", "nudge-1"])
        XCTAssertEqual(plan.nudges[1].fireAt.timeIntervalSince1970, 1240)
        XCTAssertEqual(plan.nudges[1].body, .verbatim("Taste."))
    }

    func testProgramFinishedWithHandStepAfterNamesThatStep() throws {
        let steps = [step(0, seconds: 60, text: "Mix."), step(1, seconds: nil, text: "Season by hand.")]
        let plan = NudgePlanner.plan(try state(steps: steps), syncedAt: t0, now: t0, previous: nil)
        XCTAssertEqual(plan.nudges.map(\.key), ["nudge-job-end"])
        XCTAssertEqual(plan.nudges[0].title, .text("The program is finished"))
        XCTAssertEqual(plan.nudges[0].body, .verbatim("Season by hand."))
    }

    func testCookingFinishedAtTheVeryEndSaysCheckTheRobot() throws {
        let steps = [step(0, seconds: nil, text: "Hand."), step(1, seconds: 60, text: "Mix.")]
        let plan = NudgePlanner.plan(try state(steps: steps, current: 1), syncedAt: t0, now: t0, previous: nil)
        XCTAssertEqual(plan.nudges.map(\.key), ["nudge-job-end"])
        XCTAssertEqual(plan.nudges[0].title, .text("The cooking is finished"))
        XCTAssertEqual(plan.nudges[0].body, .text("Check the robot."))
    }

    func testCoincidenceWithinOneSecondIsFolded() throws {
        // A 0.5 s step after a 60 s step ends within 1 s of the job end: only the job end stays.
        let steps = [step(0, seconds: 60, text: "Mix."), step(1, seconds: 1, text: "Pause."), step(2, seconds: nil, text: "Taste.")]
        let plan = NudgePlanner.plan(try state(steps: steps), syncedAt: t0, now: t0, previous: nil)
        XCTAssertEqual(plan.nudges.map(\.key), ["nudge-job-end"])
    }

    func testReviewStepBreaksTheChain() throws {
        let steps = [step(0, seconds: 60, text: "Mix."),
                     step(1, seconds: 180, text: "Cook.", extra: #","needsReview":true"#),
                     step(2, seconds: 30, text: "Blend.")]
        let plan = NudgePlanner.plan(try state(steps: steps), syncedAt: t0, now: t0, previous: nil)
        // Step 1 waits for the cook's review, so its start is unknown: step 0's end is folded into the job end.
        XCTAssertEqual(plan.nudges.map(\.key), ["nudge-job-end"])
        XCTAssertNil(plan.nudges.first { $0.key == "nudge-2" })
    }

    func testHotBlendStepBreaksTheChain() throws {
        let steps = [step(0, seconds: 60, text: "Mix."),
                     step(1, seconds: 180, text: "Hot blend.", extra: #","hotBlendOnRobot":true"#),
                     step(2, seconds: 30, text: "Blend.")]
        let plan = NudgePlanner.plan(try state(steps: steps), syncedAt: t0, now: t0, previous: nil)
        XCTAssertEqual(plan.nudges.map(\.key), ["nudge-job-end"])
        XCTAssertNil(plan.nudges.first { $0.key == "nudge-2" })
    }

    func testCurrentStepThatNeedsAHumanHasNoPlan() throws {
        let steps = [step(0, seconds: 60, text: "Mix.", extra: #","needsReview":true"#), step(1, seconds: 30, text: "Blend.")]
        XCTAssertEqual(NudgePlanner.plan(try state(steps: steps), syncedAt: t0, now: t0, previous: nil),
                       NudgePlan(anchor: nil, nudges: []))
    }

    // MARK: - Boundaries

    func testOneSecondStepIsFoldedAndTwoSecondsIsNot() throws {
        // The fold is inclusive at exactly 1 s: a 1 s step ends at the job end, a 2 s step is its own nudge.
        let folded = [step(0, seconds: 60, text: "Mix."), step(1, seconds: 1, text: "Pause."), step(2, seconds: nil, text: "Taste.")]
        XCTAssertEqual(NudgePlanner.plan(try state(steps: folded), syncedAt: t0, now: t0, previous: nil).nudges.map(\.key),
                       ["nudge-job-end"])
        let apart = [step(0, seconds: 60, text: "Mix."), step(1, seconds: 2, text: "Pause."), step(2, seconds: nil, text: "Taste.")]
        XCTAssertEqual(NudgePlanner.plan(try state(steps: apart), syncedAt: t0, now: t0, previous: nil).nudges.map(\.key),
                       ["nudge-job-end", "nudge-1"])
    }

    func testStepEndExactlyAtNowIsDropped() throws {
        // Step 1 ends at 1240 (t0 + 240 s). At now == 1240 it is already due, so it is dropped; step 2 stays.
        let now = t0.addingTimeInterval(240)
        let plan = NudgePlanner.plan(try state(steps: chained()), syncedAt: t0, now: now, previous: nil)
        XCTAssertEqual(plan.nudges.map(\.key), ["nudge-2"])
    }

    func testJobEndExactlyAtNowIsDropped() throws {
        // origin (the job end) is 1060. At now == origin the job-end nudge is dropped; the later step ends stay.
        let now = t0.addingTimeInterval(60)
        let plan = NudgePlanner.plan(try state(steps: chained()), syncedAt: t0, now: now, previous: nil)
        XCTAssertEqual(plan.nudges.map(\.key), ["nudge-1", "nudge-2"])
    }

    func testFollowingStepWithoutTextSaysCheckTheRobot() throws {
        let steps = [step(0, seconds: 60, text: "Mix."), step(1, seconds: nil, text: "")]
        let plan = NudgePlanner.plan(try state(steps: steps), syncedAt: t0, now: t0, previous: nil)
        XCTAssertEqual(plan.nudges.map(\.key), ["nudge-job-end"])
        XCTAssertEqual(plan.nudges[0].title, .text("The program is finished"))
        XCTAssertEqual(plan.nudges[0].body, .text("Check the robot."))
    }

    // MARK: - reconcile

    func testReconcileNamesKeepReplaceAndCancel() throws {
        let first = NudgePlanner.plan(try state(steps: chained()), syncedAt: t0, now: t0, previous: nil)
        // Same step still current, a later sync: keep the pending nudges.
        let later = try state(steps: chained(), job: #"{"kind":"MANUAL","state":"RUNNING","counting":true,"remainingMs":40000}"#)
        XCTAssertEqual(NudgePlanner.reconcile(previous: first.anchor, state: later,
                                              syncedAt: t0.addingTimeInterval(20), now: t0.addingTimeInterval(20)), .keep)
        // The current step moved on: replace them.
        let next = try state(steps: chained(), current: 1,
                             job: #"{"kind":"MANUAL","state":"RUNNING","counting":true,"remainingMs":180000}"#)
        XCTAssertEqual(NudgePlanner.reconcile(previous: first.anchor, state: next, syncedAt: t0, now: t0), .replace)
        // Paused: nothing should stay pending.
        let paused = try state(steps: chained(), job: #"{"kind":"MANUAL","state":"PAUSED","counting":false,"remainingMs":30000}"#)
        XCTAssertEqual(NudgePlanner.reconcile(previous: first.anchor, state: paused, syncedAt: t0, now: t0), .cancel)
    }
}
