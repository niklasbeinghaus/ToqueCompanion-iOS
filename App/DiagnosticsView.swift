import SwiftUI
import ToqueKit

/// The diagnostics report as plain text. It is built from the explicit values of `Input` only: the token, the phone id
/// and the pairing store are not in that type, so they cannot reach the text. The robot's id and the phone's name are
/// not in it either.
@MainActor
enum DiagnosticsReport {
    struct Input {
        let created: Date
        let appVersion: String
        let robotName: String
        let host: String
        let port: Int
        let state: StateWire?
        let clock: RobotClock
        let syncedAt: Date?
        let reachable: Bool
        let linkFailure: String?
        /// The newest journal lines, newest first; nil when not loaded.
        let journal: [JournalEntry]?
        let journalFailure: String?
    }

    static var secretLine: String {
        String(localized: "This report contains no secret: no token, no phone identifier, no key.")
    }

    /// The sheet's line about what the share carries: recipe names are in the journal and the waiting text.
    static var shareLine: String {
        String(localized: "The report also lists recipe names from the robot's journal and what it waits for. It is shared only when you tap Share.")
    }

    /// The robot's address without its own last number: `192.168.1.x`. A host name is hidden entirely.
    static func maskedHost(_ host: String) -> String {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        if parts.count == 4, parts.allSatisfy({ Int($0) != nil }) {
            return parts.dropLast().joined(separator: ".") + ".x"
        }
        return "x"
    }

    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }

    static func text(_ input: Input) -> String {
        let state = input.state
        let none = String(localized: "none")
        let notReceived = String(localized: "not received yet")
        var out: [String] = []

        func section(_ title: String) {
            out.append("")
            out.append("== \(title) ==")
        }

        out.append(String(localized: "Toque Companion diagnostics"))
        out.append("created: \(input.created.formatted(.iso8601))")

        section(String(localized: "App"))
        out.append("version: \(input.appVersion)")

        section(String(localized: "Robot"))
        out.append("name: \(input.robotName)")
        out.append("model: \(SettingsView.modelName(state?.robot.model ?? ""))")
        out.append("app version: \(nonEmpty(state?.robot.appVersion) ?? notReceived)")
        out.append("language: \(nonEmpty(state?.robot.language) ?? notReceived)")
        out.append("address: \(maskedHost(input.host)):\(input.port)")

        section(String(localized: "Link"))
        out.append("reachable: \(input.reachable)")
        out.append("last failure: \(input.linkFailure ?? none)")
        if let state {
            out.append("machine link: \(state.machine.link) (\(RobotText.link(state.machine.link).localized))")
            out.append("machine ready: \(state.machine.ready)")
            out.append("fault: \(nonEmpty(state.machine.faultCode) ?? none)")
        }
        if let line = attention(input) {
            out.append("\(String(localized: "What to look at")): \(line)")
        }

        section(String(localized: "Robot state"))
        if let state {
            out.append("protocol: \(state.protocolVersion)")
            out.append("revision: \(state.revision)")
            out.append("journal sequence: \(state.journalSeq)")
            out.append("state received: \(input.syncedAt.map { $0.formatted(.iso8601) } ?? none)")
            out.append("job: \(jobText(state.job) ?? none)")
            out.append("waiting: \(waitingText(state.waiting) ?? none)")

            section(String(localized: "Limits"))
            let limits = state.limits
            out.append("temperaturesC: \(limits.temperaturesC.isEmpty ? none : limits.temperaturesC.map(String.init).joined(separator: ", "))")
            out.append("maxSpeed: \(limits.maxSpeed)")
            out.append("maxSpeedHeated: \(limits.maxSpeedHeated)")
            out.append("maxSpeedReverse: \(limits.maxSpeedReverse)")
            out.append("whiskMaxSpeed: \(limits.whiskMaxSpeed)")
            out.append("maxTempNoStirC: \(limits.maxTempNoStirC)")
            out.append("hotC: \(limits.hotC)")
            out.append("minMs: \(limits.minMs)")
            out.append("maxMs: \(limits.maxMs)")
            out.append("maxMsHighSpeed: \(limits.maxMsHighSpeed)")
            out.append("pauseMaxMs: \(limits.pauseMaxMs)")
            out.append("manualMinMs: \(limits.manualMinMs)")
            out.append("highSpeedAbove: \(limits.highSpeedAbove)")
            out.append("heatNoStir: \(limits.heatNoStir)")
        } else {
            out.append(notReceived)
        }

        section(String(localized: "Last journal lines"))
        if let journal = input.journal {
            if journal.isEmpty {
                out.append(none)
            }
            for entry in journal.prefix(50) {
                let time = entry.at > 0 ? input.clock.date(robotMs: entry.at).formatted(.iso8601) : "-"
                let text = entry.text.isEmpty ? "-" : entry.text
                out.append("#\(entry.seq) | \(time) | \(entry.kind) | \(entry.origin.kind) | \(text)")
            }
        } else {
            out.append(input.journalFailure ?? String(localized: "not loaded yet"))
        }

        out.append("")
        out.append(secretLine)
        return out.joined(separator: "\n")
    }

    /// The line for "what to look at" when the link is not ready; nil when it is.
    static func attention(_ input: Input) -> String? {
        if !input.reachable {
            return String(localized: "The phone cannot reach the robot at this address. Check that the phone and the robot are on the same Wi-Fi, and that the robot is switched on.")
        }
        guard let state = input.state else {
            return String(localized: "No state received yet. Check the address above, and that the robot is on.")
        }
        if state.machine.link != "READY" {
            return String(localized: "The robot's link is not ready. Look at the robot's own screen for what it shows, and restart the robot if it stays that way.")
        }
        return nil
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value, !value.isEmpty else { return nil }
        return value
    }

    private static func jobText(_ job: JobWire?) -> String? {
        guard let job else { return nil }
        return "\(job.kind), \(job.state), phase \(job.phaseIndex)/\(job.phaseCount), remaining \(job.remainingMs) ms"
    }

    private static func waitingText(_ waiting: WaitingWire?) -> String? {
        guard let waiting else { return nil }
        return "\(waiting.title), \(waiting.servings) servings"
    }
}

/// Read-only diagnostics, pushed from Settings. One primary action: share the report as plain text. The preview
/// on screen is the same text that is shared.
struct DiagnosticsView: View {
    let live: LiveModel
    @State private var journal: [JournalEntry]?
    @State private var journalFailure: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(DiagnosticsReport.secretLine)
                    .font(.body)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(DiagnosticsReport.shareLine)
                    .font(.body)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(report)
                    .font(.footnote.monospaced())
                    .foregroundStyle(Theme.text)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .safeAreaInset(edge: .bottom) {
            ShareLink(item: report) {
                Text("Share this report")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.background)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(Theme.accent, in: Capsule())
                    .contentShape(Capsule())
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity)
            .background(Theme.background)
        }
        .toqueBackground()
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Diagnostics")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.background, for: .navigationBar)
        .task(id: live.state?.journalSeq) { await loadJournal() }
        .refreshable { await loadJournal() }
    }

    private var report: String {
        return DiagnosticsReport.text(DiagnosticsReport.Input(
            created: Date(),
            appVersion: DiagnosticsReport.appVersion,
            robotName: live.robotName,
            host: live.pairing?.config.host ?? "",
            port: live.pairing?.config.port ?? 0,
            state: live.state,
            clock: RobotClock(state: live.state, syncedAt: live.syncedAt),
            syncedAt: live.syncedAt,
            reachable: live.reachable,
            linkFailure: live.lastFailure,
            journal: journal,
            journalFailure: journalFailure))
    }

    private func loadJournal() async {
        do {
            guard let api = live.api else { return }
            let page = try await api.journal(after: 0, limit: 50)
            journal = page.entries
            journalFailure = nil
        } catch {
            journal = nil
            journalFailure = JournalView.phase(for: error).message ?? String(localized: "Something went wrong.")
        }
    }
}
