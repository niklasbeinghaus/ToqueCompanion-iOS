import Foundation

// Counter mode, pure logic: one spoken sentence becomes one command from a closed set, and the state becomes a
// grounded sentence to say back. No Speech framework, no microphone, no UI. The app maps the results.

/// What a spoken sentence asks for. The app can perform `pause`, `resume` and `stop`; the others only answer.
/// There is no start, no next step, no skip: a sentence that would need one is `nothing`.
public enum VoiceCommand: String, CaseIterable, Sendable {
    case pause, resume, stop, status, timeLeft, currentStep, nextStep, repeatThat, nothing

    /// Parses one recognised sentence (English, German or French). Anything ambiguous, unknown or unsafe is `.nothing`.
    public static func parse(_ text: String) -> VoiceCommand {
        VoiceGrammar.parse(text)
    }
}

/// The grammar behind `VoiceCommand.parse`: fold the text, drop filler, and accept only a whole sentence that is exactly
/// one known phrase. Two commands in one sentence, or any word that is not filler and not part of a phrase, is `.nothing`.
enum VoiceGrammar {
    /// Words that carry no meaning for a command: politeness, articles, auxiliaries, robot names and cooking nouns
    /// that only say "this is about the robot". Removed before matching.
    static let fillers: Set<String> = [
        "hey", "hi", "hallo", "ok", "okay", "please", "bitte", "mal", "sag", "say", "svp",
        "s", "il", "t", "l", "te", "plait", "moi", "mir", "mich", "ich", "du",
        "the", "a", "an", "de", "das", "der", "die", "den", "dem", "ein", "eine", "im", "bei",
        "la", "le", "les", "ca", "ce", "es", "est", "ist", "is", "are", "we", "wir", "on", "now", "it", "that",
        "bin", "gerade", "jetzt", "noch",
        "robot", "roboter", "monsieur", "cuisine", "machine", "cooking", "kochen", "cuisson",
    ]

    /// Exact phrases (folded, filler-free, space-joined) for each command.
    static let phrases: [String: VoiceCommand] = {
        let table: [(VoiceCommand, [String])] = [
            (.pause, ["pause", "pausieren", "pausier", "pausiere", "anhalten", "halt", "arrete"]),
            (.stop, ["stop", "stopp", "stoppen", "abbrechen", "abort", "arret"]),
            (.resume, ["resume", "continue", "weiter", "weitermachen", "weiter machen", "fortsetzen", "fortfahren",
                       "reprends", "reprendre"]),
            (.status, ["status", "wie steht", "wie stehts", "how going", "what going", "was lauft", "quel etat",
                       "ou en"]),
            (.timeLeft, ["how long", "how long left", "how much time", "how much time left", "time left",
                         "remaining time", "wie lange", "wie viel zeit", "wieviel zeit", "wie viel zeit ubrig",
                         "combien temps", "combien temps reste", "temps restant"]),
            (.currentStep, ["what step", "which step", "current step", "welcher schritt", "aktueller schritt",
                            "quelle etape", "etape en cours"]),
            (.nextStep, ["what next", "whats next", "what next step", "what comes next", "was kommt",
                         "was kommt als nachstes", "und danach", "und dann", "et apres", "quoi ensuite",
                         "qu qui suit"]),
            (.repeatThat, ["repeat", "again", "wiederholen", "wiederhole", "wiederhol", "nochmal", "repete",
                           "repeter", "redis", "pardon"] ),
        ]
        var map: [String: VoiceCommand] = [:]
        for (command, list) in table {
            for phrase in list {
                precondition(map[phrase] == nil, "voice phrase listed twice: \(phrase)")
                map[phrase] = command
            }
        }
        return map
    }()

    static func parse(_ text: String) -> VoiceCommand {
        let words = tokens(text).filter { !fillers.contains($0) }
        guard !words.isEmpty else { return .nothing }
        return phrases[words.joined(separator: " ")] ?? .nothing
    }

    /// Lowercased, accents removed, split on everything that is not a letter ("s'il", "what's", "répète-moi" all split).
    /// "noch mal" is joined to "nochmal" first: "noch" is filler, and "nochmal" is a repeat.
    static func tokens(_ text: String) -> [String] {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        let parts = folded.components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
        var joined: [String] = []
        var i = 0
        while i < parts.count {
            if parts[i] == "noch", i + 1 < parts.count, parts[i + 1] == "mal" {
                joined.append("nochmal")
                i += 2
            } else {
                joined.append(parts[i])
                i += 1
            }
        }
        return joined
    }
}

/// The spoken answers, built from the robot's state. Every sentence is a catalog key or verbatim robot content.
/// Returns nil for the commands that act (`pause`, `resume`, `stop`) or do nothing (`nothing`): the app handles those.
public enum VoiceAnswer {
    /// A state older than this is said to be stale, and the answer starts by saying so.
    public static let staleAfter: TimeInterval = 10

    public static func answer(to command: VoiceCommand, state: StateWire, now: Date, syncedAt: Date) -> UIText? {
        let body: UIText
        switch command {
        case .status: body = status(state, now: now, syncedAt: syncedAt)
        case .timeLeft: body = timeLeft(state, now: now, syncedAt: syncedAt)
        case .currentStep, .repeatThat: body = currentStep(state)
        case .nextStep: body = nextStep(state)
        case .pause, .resume, .stop, .nothing: return nil
        }
        guard now.timeIntervalSince(syncedAt) > staleAfter else { return body }
        return .text(
            "Not live: the robot has not answered since %@. %@",
            .verbatim(syncedAt.formatted(.dateTime.hour().minute().second())), body
        )
    }

    // MARK: Answers

    static func status(_ state: StateWire, now: Date, syncedAt: Date) -> UIText {
        var parts: [UIText]
        if let job = activeJob(state) {
            let head = UIText.text(
                "%@: %@.",
                RobotText.jobKind(kind: job.kind, kindLabel: job.kindLabel),
                RobotText.jobState(job.state)
            )
            parts = [head, timeLeft(state, now: now, syncedAt: syncedAt)]
        } else {
            parts = [.text("Nothing is running.")]
        }
        if state.machine.tempKnown && state.machine.tempC > 0 {
            parts.append(.text("Temperature: %@ °C.", .verbatim(String(state.machine.tempC))))
        }
        return parts.dropFirst().reduce(parts[0]) { join($0, $1) }
    }

    static func timeLeft(_ state: StateWire, now: Date, syncedAt: Date) -> UIText {
        guard let job = activeJob(state) else { return .text("Nothing is running.") }
        let ms = JobClock.remainingMs(job, syncedAt: syncedAt, now: now)
        let left = UIText.text("%@ left.", .verbatim(clock(ms)))
        if job.state == "PAUSED" {
            return join(RobotText.pausedNote(reason: job.pause?.reason ?? ""), left)
        }
        return left
    }

    /// "Step x of y: <text>", with x = index + 1. y is the robot's step count when it sent one.
    static func currentStep(_ state: StateWire) -> UIText {
        guard let session = state.session else { return .text("No recipe is open on the robot.") }
        let total = session.stepCount > 0 ? session.stepCount : session.steps.count
        guard let step = session.steps.first(where: { $0.index == session.current }) else {
            return .text("Step %@ of %@.", .verbatim(String(session.current + 1)), .verbatim(String(total)))
        }
        let number = String(step.index + 1)
        var result: UIText = step.text.isEmpty
            ? .text("Step %@ of %@.", .verbatim(number), .verbatim(String(total)))
            : .text("Step %@ of %@: %@", .verbatim(number), .verbatim(String(total)), .verbatim(step.text))
        if isHand(step) { result = join(result, handDone()) }
        return result
    }

    /// The step after the current one, its text verbatim; a hand step says it is done by hand on the robot.
    static func nextStep(_ state: StateWire) -> UIText {
        guard let session = state.session else { return .text("No recipe is open on the robot.") }
        guard let pos = session.steps.firstIndex(where: { $0.index == session.current }) else {
            return .text("Next step is on the robot.")
        }
        guard pos + 1 < session.steps.count else { return .text("This is the last step.") }
        let next = session.steps[pos + 1]
        var result: UIText = next.text.isEmpty
            ? .text("Next step is on the robot.")
            : .text("Next step: %@", .verbatim(next.text))
        if isHand(next) { result = next.text.isEmpty ? handDone() : join(result, handDone()) }
        return result
    }

    // MARK: Helpers

    /// The job when it is in progress (STARTING, RUNNING, STOPPING, PAUSED); nil when none is.
    static func activeJob(_ state: StateWire) -> JobWire? {
        guard let job = state.job, JobActivity.activeStates.contains(job.state) else { return nil }
        return job
    }

    /// A step the robot does not time or drive: the cook does it by hand.
    static func isHand(_ step: StepWire) -> Bool {
        step.machine == nil && step.weigh == nil
    }

    static func handDone() -> UIText {
        .text("This step is done by hand, then confirmed on the robot.")
    }

    static func join(_ first: UIText, _ second: UIText) -> UIText {
        .text("%@ %@", first, second)
    }

    /// Minutes and seconds (hours only when needed), rounded up to the second: "2:05", "1:02:09". No unit words.
    static func clock(_ ms: Int) -> String {
        let total = (max(ms, 0) + 999) / 1000
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        let ss = secs < 10 ? "0\(secs)" : "\(secs)"
        if hours > 0 {
            let mm = minutes < 10 ? "0\(minutes)" : "\(minutes)"
            return "\(hours):\(mm):\(ss)"
        }
        return "\(minutes):\(ss)"
    }
}
