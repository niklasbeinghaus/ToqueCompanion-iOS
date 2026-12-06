import XCTest
@testable import ToqueKit

final class LiveJobTests: XCTestCase {
    private func state(job: String, can: String = "{}", weightValid: Bool = true) throws -> StateWire {
        let json = """
        {"protocol":1,"revision":7,"serverTime":1000,
         "machine":{"link":"READY","linkLabel":"Base prête","tempC":42,"targetTempC":60,"weightG":350,"weightValid":\(weightValid)},
         "job":\(job),"can":\(can)}
        """
        return try JSONDecoder().decode(StateWire.self, from: Data(json.utf8))
    }

    private let running = """
    {"kind":"MANUAL","kindLabel":"Manual cooking","label":"Chop","state":"RUNNING","counting":true,
     "remainingMs":60000,"speed":3}
    """

    func testRemainingCountsDownOnlyWhileRunning() throws {
        let s = try state(job: running)
        let job = try XCTUnwrap(s.job)
        let t0 = Date(timeIntervalSince1970: 100)
        XCTAssertEqual(JobClock.remainingMs(job, syncedAt: t0, now: t0), 60_000)
        XCTAssertEqual(JobClock.remainingMs(job, syncedAt: t0, now: t0.addingTimeInterval(12.5)), 47_500)
        XCTAssertEqual(JobClock.remainingMs(job, syncedAt: t0, now: t0.addingTimeInterval(999)), 0)
    }

    func testPausedJobDoesNotCountAndHasNoEnd() throws {
        let paused = running.replacingOccurrences(of: "\"RUNNING\"", with: "\"PAUSED\"")
            .replacingOccurrences(of: "\"counting\":true", with: "\"counting\":false")
        let job = try XCTUnwrap(try state(job: paused).job)
        let t0 = Date(timeIntervalSince1970: 100)
        XCTAssertEqual(JobClock.remainingMs(job, syncedAt: t0, now: t0.addingTimeInterval(30)), 60_000)
        XCTAssertNil(JobClock.endsAt(job, syncedAt: t0))
    }

    func testEndDateIsSyncTimePlusRemaining() throws {
        let job = try XCTUnwrap(try state(job: running).job)
        let t0 = Date(timeIntervalSince1970: 100)
        XCTAssertEqual(JobClock.endsAt(job, syncedAt: t0), Date(timeIntervalSince1970: 160))
    }

    func testActivityValuesFromRunningJob() throws {
        let t0 = Date(timeIntervalSince1970: 100)
        let values = try XCTUnwrap(JobActivity.from(try state(job: running), syncedAt: t0))
        XCTAssertEqual(values.stepLabel, "Chop")
        XCTAssertEqual(values.kind, .text("Manual cooking"))
        XCTAssertEqual(values.endsAt, Date(timeIntervalSince1970: 160))
        XCTAssertEqual(values.tempC, 42)
        XCTAssertEqual(values.targetTempC, 60)
        XCTAssertEqual(values.speed, 3)
        XCTAssertEqual(values.weightG, 350)
        XCTAssertFalse(values.isPaused)
    }

    func testWeightHiddenWhenNotValid() throws {
        let t0 = Date(timeIntervalSince1970: 100)
        let values = try XCTUnwrap(JobActivity.from(try state(job: running, weightValid: false), syncedAt: t0))
        XCTAssertNil(values.weightG)
    }

    func testPausedActivityFreezesTimeAndHasNoEnd() throws {
        let paused = running.replacingOccurrences(of: "\"RUNNING\"", with: "\"PAUSED\"")
            .replacingOccurrences(of: "\"counting\":true", with: "\"counting\":false")
        let t0 = Date(timeIntervalSince1970: 100)
        let values = try XCTUnwrap(JobActivity.from(try state(job: paused), syncedAt: t0))
        XCTAssertTrue(values.isPaused)
        XCTAssertNil(values.endsAt)
        XCTAssertEqual(values.remainingMsAtSync, 60_000)
    }

    func testNoActivityWithoutActiveJob() throws {
        let t0 = Date()
        XCTAssertNil(JobActivity.from(try state(job: "null"), syncedAt: t0))
        let finished = running.replacingOccurrences(of: "\"RUNNING\"", with: "\"FINISHED\"")
        XCTAssertNil(JobActivity.from(try state(job: finished), syncedAt: t0))
    }

    func testActivityLifecycle() {
        let values = JobActivity(kind: .verbatim(""), stepLabel: "", state: "RUNNING", syncedAt: Date(), remainingMsAtSync: 0,
                                 endsAt: nil, tempC: 0, targetTempC: 0, speed: 0, weightG: nil)
        XCTAssertEqual(ActivityRules.action(current: values, hasLiveActivity: false), .start)
        XCTAssertEqual(ActivityRules.action(current: values, hasLiveActivity: true), .update)
        XCTAssertEqual(ActivityRules.action(current: nil, hasLiveActivity: true), .end)
        XCTAssertEqual(ActivityRules.action(current: nil, hasLiveActivity: false), ActivityAction.none)
    }

    func testPauseGatedByPermission() throws {
        let allowed = try state(job: running, can: #"{"pause":{"allowed":true},"resume":{"allowed":false,"code":"not_paused","reason":"Not paused"}}"#)
        XCTAssertEqual(Controls.status(.pause, in: allowed), ControlStatus(enabled: true))
        XCTAssertEqual(Controls.status(.resume, in: allowed), ControlStatus(enabled: false, reason: .text("The cooking is not paused.")))
    }

    func testMissingPermissionReadsAsRefused() throws {
        let s = try state(job: running, can: #"{"stop":{"allowed":false}}"#)
        XCTAssertFalse(Controls.status(.pause, in: s).enabled)
        XCTAssertEqual(Controls.status(.stop, in: s).reason, .text("Not allowed right now"))
    }

    func testReadyIsNeverEnabledFromTheProtocol() throws {
        let s = try state(job: running, can: #"{"pause":{"allowed":true}}"#)
        XCTAssertFalse(Controls.status(.ready, in: s).enabled)
        XCTAssertFalse(Controls.status(.pause, in: nil).enabled)
    }
}
