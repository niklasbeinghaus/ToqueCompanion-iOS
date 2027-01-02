import Foundation
import ToqueKit

/// One manual cooking as the phone sets it up. Duration is in milliseconds, as the robot's `limits` are.
struct ManualDraft: Equatable {
    var ms: Int
    /// 0 (no heating) or a value of `limits.temperaturesC`.
    var tempC: Int
    var speed: Int
    var reverse: Bool
    var whisk: Bool

    var accessory: String { whisk ? "WHISK" : "BLADE" }
}

extension ManualDraft {
    /// The manual cooking the robot runs or has paused, as the draft the rules check.
    init(job: JobWire) {
        self.init(
            ms: job.totalMs,
            tempC: job.tempC,
            speed: job.speed,
            reverse: job.reverse,
            whisk: job.accessory == "WHISK")
    }
}

/// The robot's rules for a manual cooking, read from `limits` and mirrored from the robot's own check, so the sheet
/// explains a refusal before the robot has to give it. The robot still checks every command again.
enum ManualRules {
    static let minuteMs = 60_000

    /// True when the robot sent every bound this sheet needs. A zero means "not sent" (an older robot): nothing is
    /// invented in its place, the sheet stays shut.
    static func hasLimits(_ l: LimitsWire) -> Bool {
        !l.temperaturesC.isEmpty
            && l.maxSpeed > 0 && l.maxSpeedHeated > 0 && l.maxSpeedReverse > 0 && l.whiskMaxSpeed > 0
            && l.manualMinMs > 0 && l.maxMs > 0 && l.maxMsHighSpeed > 0 && l.highSpeedAbove > 0
            && (!l.heatNoStir || l.maxTempNoStirC > 0)
    }

    /// The longest time at this speed. Strictly above `highSpeedAbove` (the robot's own rule) the high-speed maximum applies.
    static func maxMs(speed: Int, _ l: LimitsWire) -> Int {
        speed > l.highSpeedAbove ? l.maxMsHighSpeed : l.maxMs
    }

    /// The time rule alone, at the speed the job runs at: the minimum, then the longest that speed allows. Nil when the
    /// time is within the robot's bounds. The time modal uses it on its own.
    static func timeProblem(ms: Int, speed: Int, _ l: LimitsWire) -> UIText? {
        if ms < l.manualMinMs {
            return .text("The time is at least %@.", .verbatim(duration(l.manualMinMs)))
        }
        let longest = maxMs(speed: speed, l)
        if ms > longest {
            if speed > l.highSpeedAbove {
                return .text("Above speed %@, the time is at most %@.", .verbatim("\(l.highSpeedAbove)"), .verbatim(duration(longest)))
            }
            return .text("The time is at most %@.", .verbatim(duration(longest)))
        }
        return nil
    }

    /// The first rule the draft breaks, in one plain sentence, or nil when the robot will accept it.
    static func problem(_ d: ManualDraft, _ l: LimitsWire) -> UIText? {
        if let time = timeProblem(ms: d.ms, speed: d.speed, l) {
            return time
        }
        if d.speed > l.maxSpeed {
            return .text("The speed is at most %@.", .verbatim("\(l.maxSpeed)"))
        }
        if d.speed == 0 {
            if d.tempC == 0 {
                return .text("Speed 0 only heats without stirring. Choose a temperature, or a speed of at least 1.")
            }
            if !l.heatNoStir {
                return .text("This robot cannot heat without stirring. Choose a speed of at least 1.")
            }
            if d.tempC > l.maxTempNoStirC {
                return .text("Without stirring, the temperature is at most %@ °C.", .verbatim("\(l.maxTempNoStirC)"))
            }
            if d.reverse {
                return .text("Without stirring, the blade only turns normally.")
            }
        }
        if d.tempC > 0 && d.speed > l.maxSpeedHeated {
            return .text("While heating, the speed is at most %@.", .verbatim("\(l.maxSpeedHeated)"))
        }
        if d.reverse && d.speed > l.maxSpeedReverse {
            return .text("In reverse, the speed is at most %@.", .verbatim("\(l.maxSpeedReverse)"))
        }
        if d.whisk && d.speed > l.whiskMaxSpeed {
            return .text("With the whisk, the speed is at most %@.", .verbatim("\(l.whiskMaxSpeed)"))
        }
        if d.tempC > 0 && !l.temperaturesC.contains(d.tempC) {
            return .text("This temperature is not on the robot.")
        }
        return nil
    }

    /// The temperature choices: no heating, then the robot's own table.
    static func temperatureChoices(_ l: LimitsWire) -> [Int] {
        [0] + l.temperaturesC
    }

    /// The sheet's starting values: one minute at speed 2, kept inside the robot's bounds.
    static func initial(_ l: LimitsWire) -> ManualDraft {
        let minMs = max(l.manualMinMs, minuteMs)
        return ManualDraft(
            ms: min(max(minuteMs, minMs), max(l.maxMs, minMs)),
            tempC: 0,
            speed: min(2, l.maxSpeed),
            reverse: false,
            whisk: false)
    }

    /// The summary line in the robot's pattern: "10 min · 100 °C · speed 1".
    static func summary(_ d: ManualDraft) -> String {
        var parts = [duration(d.ms)]
        parts.append(d.tempC > 0 ? String(localized: "\(d.tempC) °C") : String(localized: "No heating"))
        parts.append(String(localized: "speed \(d.speed)"))
        if d.reverse { parts.append(String(localized: "reverse")) }
        if d.whisk { parts.append(String(localized: "whisk")) }
        return parts.joined(separator: " · ")
    }

    /// A duration in words: "10 min", "45 s", "1 min 30 s".
    static func duration(_ ms: Int) -> String {
        let total = max(ms, 0)
        let minutes = total / minuteMs
        let seconds = (total % minuteMs) / 1000
        if minutes == 0 { return String(localized: "\(seconds) s") }
        if seconds == 0 { return String(localized: "\(minutes) min") }
        return String(localized: "\(minutes) min \(seconds) s")
    }
}

/// The four programmes, as prefills of the manual cooking. They are not routes and not robot programmes: the robot
/// only ever receives a manual cooking. Each one is offered only when its values pass the robot's rules here.
enum ManualPreset: CaseIterable {
    case knead, steam, brown, toast

    /// The values this preset prefills, or nil when this robot would refuse them (the chip is then hidden).
    ///
    /// - knead: speed 3 in reverse, no heat, 10 min. Reverse is what kneading needs, and 3 is the robot's own
    ///   reverse limit on the Connect.
    /// - steam: 100 °C at speed 2 (heated speed is capped), 20 min.
    /// - brown: the highest table temperature the robot heats without stirring, speed 0, 5 min. Only with `heatNoStir`.
    /// - toast: the robot's own Rissoler setting (speed 1, reverse, 7 min), heated at the highest table temperature
    ///   up to 130 °C.
    func draft(_ l: LimitsWire) -> ManualDraft? {
        let candidate: ManualDraft
        switch self {
        case .knead:
            candidate = ManualDraft(ms: 10 * ManualRules.minuteMs, tempC: 0, speed: 3, reverse: true, whisk: false)
        case .steam:
            guard l.temperaturesC.contains(100) else { return nil }
            candidate = ManualDraft(ms: 20 * ManualRules.minuteMs, tempC: 100, speed: 2, reverse: false, whisk: false)
        case .brown:
            guard l.heatNoStir, let c = l.temperaturesC.filter({ $0 <= l.maxTempNoStirC }).max() else { return nil }
            candidate = ManualDraft(ms: 5 * ManualRules.minuteMs, tempC: c, speed: 0, reverse: false, whisk: false)
        case .toast:
            guard let c = l.temperaturesC.filter({ $0 <= 130 }).max() else { return nil }
            candidate = ManualDraft(ms: 7 * ManualRules.minuteMs, tempC: c, speed: 1, reverse: true, whisk: false)
        }
        return ManualRules.problem(candidate, l) == nil ? candidate : nil
    }

    var symbol: String {
        switch self {
        case .knead: "arrow.triangle.2.circlepath"
        case .steam: "humidity"
        case .brown: "flame"
        case .toast: "frying.pan"
        }
    }

    var title: String {
        switch self {
        case .knead: String(localized: "Knead")
        case .steam: String(localized: "Steam")
        case .brown: String(localized: "Brown")
        case .toast: String(localized: "Toast")
        }
    }
}
