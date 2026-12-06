import XCTest
@testable import ToqueKit

extension DemoCook.Texts {
    /// The English sample the tests compare against. The app passes its own localized text.
    static let english = DemoCook.Texts(
        title: "Demo: a quick sauce",
        stepOne: "Melt the butter with the onion for one minute.",
        handPrompt: "Add the herbs, then tap Ready.",
        stepThree: "Stir in the cream and warm it for one minute.",
        summaryOne: "1 min · 60 °C · speed 3",
        summaryThree: "1 min · 80 °C · speed 2",
        language: "en")
}

final class DemoCookTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000)

    private func at(_ ms: Int) -> Date { t0.addingTimeInterval(Double(ms) / 1000) }

    /// A clock started at t0 and read at cook time `ms`, with no pause.
    private func state(atMs ms: Int, clock: DemoCook.Clock? = nil) -> StateWire {
        DemoCook.state(clock: clock ?? DemoCook.Clock(startedAt: t0), now: at(ms), texts: .english)
    }

    func testCookTimeIsMonotonicAndCapped() {
        let clock = DemoCook.Clock(startedAt: t0)
        var previous = -1
        for ms in stride(from: 0, through: 200_000, by: 250) {
            let now = clock.cookMs(at: at(ms))
            XCTAssertGreaterThanOrEqual(now, previous)
            previous = now
        }
        XCTAssertEqual(previous, DemoCook.totalMs)
    }

    func testStepBoundariesLandWhereTheRecipeSaysThey_do() {
        // Step 1 (machine) until 60 s.
        let before = state(atMs: 59_900)
        XCTAssertEqual(before.session?.current, 0)
        XCTAssertEqual(before.job?.state, "RUNNING")
        XCTAssertEqual(before.job?.label, DemoCook.Texts.english.stepOne)
        XCTAssertEqual(before.job?.remainingMs, 100)

        // Hand step from 60 s to 120 s: no job, the robot waits on step 2.
        let handStart = state(atMs: 60_000)
        XCTAssertEqual(handStart.session?.current, 1)
        XCTAssertNil(handStart.job)
        XCTAssertEqual(handStart.session?.done, [0])
        XCTAssertEqual(handStart.session?.waitingFor, "hand")

        // Step 3 (machine) from 120 s.
        let stepThree = state(atMs: 120_000)
        XCTAssertEqual(stepThree.session?.current, 2)
        XCTAssertEqual(stepThree.job?.state, "RUNNING")
        XCTAssertEqual(stepThree.job?.label, DemoCook.Texts.english.stepThree)
        XCTAssertEqual(stepThree.job?.remainingMs, 60_000)
        XCTAssertEqual(stepThree.session?.waitingFor, "nothing")
    }

    func testWaitingStateAppearsAndClears() {
        // Every second of the cook: waiting exactly during the hand step, and never once the cook has finished.
        for ms in stride(from: 0, to: DemoCook.totalMs, by: 1_000) {
            let expected = (60_000..<120_000).contains(ms) ? "hand" : "nothing"
            XCTAssertEqual(state(atMs: ms).session?.waitingFor, expected, "at \(ms) ms")
        }
        XCTAssertNil(state(atMs: DemoCook.totalMs).session)
    }

    func testReadyEndsTheHandStepEarly() {
        var clock = DemoCook.Clock(startedAt: t0)
        clock.ready(at: at(65_000))
        let after = state(atMs: 65_000, clock: clock)
        XCTAssertEqual(after.session?.current, 2)
        XCTAssertEqual(after.session?.waitingFor, "nothing")
        XCTAssertEqual(after.job?.state, "RUNNING")
        XCTAssertEqual(after.job?.remainingMs, 60_000)
    }

    func testJobFinishesAtTheEndOfTheCook() {
        let end = state(atMs: 180_000)
        XCTAssertEqual(end.job?.state, "FINISHED")
        XCTAssertEqual(end.job?.counting, false)
        XCTAssertEqual(end.job?.remainingMs, 0)
        XCTAssertNil(end.session)
        XCTAssertEqual(end.last?.outcome, "finished")
        XCTAssertEqual(end.machine.weightG, DemoCook.weightG)
        XCTAssertTrue(end.machine.weightValid)
        XCTAssertTrue(end.can.clear.allowed)
    }

    func testPauseFreezesTheRemainingTime() throws {
        var clock = DemoCook.Clock(startedAt: t0)
        clock.pause(at: at(20_000))
        let paused = DemoCook.state(clock: clock, now: at(20_000), texts: .english)
        let later = DemoCook.state(clock: clock, now: at(50_000), texts: .english)
        XCTAssertEqual(paused.job?.state, "PAUSED")
        XCTAssertEqual(later.job?.state, "PAUSED")
        XCTAssertEqual(later.job?.counting, false)
        XCTAssertEqual(later.job?.remainingMs, 40_000)
        XCTAssertEqual(later.job?.remainingMs, paused.job?.remainingMs)
        XCTAssertEqual(later.job?.pause?.reason, "USER")
        XCTAssertTrue(later.can.resume.allowed)
        XCTAssertFalse(later.can.pause.allowed)
        XCTAssertTrue(later.can.stop.allowed)

        clock.resume(at: at(50_000))
        let resumed = DemoCook.state(clock: clock, now: at(52_000), texts: .english)
        XCTAssertEqual(resumed.job?.state, "RUNNING")
        XCTAssertEqual(resumed.job?.remainingMs, 38_000)
    }

    func testStopEndsTheJobAsAbortedAndCanBeClearedAgain() {
        var clock = DemoCook.Clock(startedAt: t0)
        clock.pause(at: at(10_000))
        clock.stop(at: at(15_000))
        let stopped = DemoCook.state(clock: clock, now: at(30_000), texts: .english)
        XCTAssertEqual(stopped.job?.state, "ABORTED")
        XCTAssertNil(stopped.session)
        XCTAssertEqual(stopped.last?.outcome, "stopped")
        XCTAssertEqual(stopped.job?.remainingMs, 50_000)
        XCTAssertTrue(stopped.can.clear.allowed)
        XCTAssertFalse(stopped.can.resume.allowed)

        clock.restart(at: at(30_000))
        let again = DemoCook.state(clock: clock, now: at(30_000), texts: .english)
        XCTAssertEqual(again.job?.state, "RUNNING")
        XCTAssertEqual(again.session?.current, 0)
    }

    func testPermissionsFollowTheCook() {
        let running = state(atMs: 10_000)
        XCTAssertTrue(running.can.pause.allowed)
        XCTAssertFalse(running.can.resume.allowed)
        XCTAssertFalse(running.can.start.allowed)
        XCTAssertFalse(running.can.adjust.allowed)
        XCTAssertFalse(running.can.tare.allowed)
        XCTAssertFalse(running.can.stopRecipe.allowed)

        let hand = state(atMs: 90_000)
        XCTAssertFalse(hand.can.pause.allowed)
        XCTAssertTrue(hand.can.stopRecipe.allowed)
    }

    func testTheNudgePlannerHasAUsableCookToPlan() {
        let now = at(10_000)
        let plan = NudgePlanner.plan(state(atMs: 10_000), syncedAt: now, now: now, previous: nil)
        XCTAssertFalse(plan.nudges.isEmpty)
        XCTAssertEqual(state(atMs: 10_000).machine.link, "READY")
    }

    func testTemperatureRampsAndTheMachineReportsAReadyLink() {
        var previous = -1
        for ms in stride(from: 0, through: 60_000, by: 1_000) {
            let s = state(atMs: ms)
            XCTAssertGreaterThanOrEqual(s.machine.tempC, previous)
            previous = s.machine.tempC
            XCTAssertEqual(s.machine.link, "READY")
            XCTAssertTrue(s.machine.hasSample)
        }
        XCTAssertEqual(state(atMs: 60_000).machine.tempC, 60)
        XCTAssertEqual(state(atMs: 180_000).machine.tempC, 80)
    }

    func testVisibleKeyChangesOnlyWhenTheScreenMustChange() {
        var clock = DemoCook.Clock(startedAt: t0)
        let running = DemoCook.visibleKey(DemoCook.state(clock: clock, now: at(10_000), texts: .english))
        XCTAssertEqual(running, DemoCook.visibleKey(DemoCook.state(clock: clock, now: at(11_000), texts: .english)))
        clock.pause(at: at(12_000))
        XCTAssertNotEqual(running, DemoCook.visibleKey(DemoCook.state(clock: clock, now: at(12_000), texts: .english)))
    }
}
