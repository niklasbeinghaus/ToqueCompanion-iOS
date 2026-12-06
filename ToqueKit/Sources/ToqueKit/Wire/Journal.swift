import Foundation

// GET /api/journal (JournalPage). Mirrors Wire.kt: JournalEntry and JournalPage.

public struct JournalEntry: Decodable, Equatable, Sendable {
    public var seq = 0
    public var at = 0
    public var kind = ""
    public var text = ""
    /// Alert category (waiting, step_end, job_end, pause), or empty when the line does not alert.
    public var alert = ""
    public var origin = Origin()
    public var activityId = 0
    /// Step concerned, -1 when none.
    public var stepIndex = -1
    public var elapsedMs = 0
    public var detail = ""

    public init() {}

    enum CodingKeys: String, CodingKey {
        case seq, at, kind, text, alert, origin, activityId, stepIndex, elapsedMs, detail
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        seq = c.value(.seq, seq)
        at = c.value(.at, at)
        kind = c.value(.kind, kind)
        text = c.value(.text, text)
        alert = c.value(.alert, alert)
        origin = c.value(.origin, origin)
        activityId = c.value(.activityId, activityId)
        stepIndex = c.value(.stepIndex, stepIndex)
        elapsedMs = c.value(.elapsedMs, elapsedMs)
        detail = c.value(.detail, detail)
    }
}

public struct JournalPage: Decodable, Equatable, Sendable {
    /// Number of the last line written (0 when none).
    public var lastSeq = 0
    /// Newest first.
    public var entries: [JournalEntry] = []
    /// Newest first.
    public var activities: [ActivityWire] = []

    public init() {}

    enum CodingKeys: String, CodingKey { case lastSeq, entries, activities }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        lastSeq = c.value(.lastSeq, lastSeq)
        entries = c.array(.entries)
        activities = c.array(.activities)
    }
}
