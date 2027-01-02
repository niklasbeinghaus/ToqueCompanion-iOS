import SwiftUI
import ToqueKit

/// The robot's clock against the phone's, from the last state reply. Journal and activity times are shown on the
/// phone's clock, so a phone with a wrong clock still reads the right times.
struct RobotClock: Equatable {
    /// Robot clock minus phone clock, in seconds. Zero until the robot has answered.
    let skew: TimeInterval

    init(state: StateWire?, syncedAt: Date?) {
        if let state, let syncedAt, state.serverTime > 0 {
            skew = Double(state.serverTime) / 1000 - syncedAt.timeIntervalSince1970
        } else {
            skew = 0
        }
    }

    func date(robotMs: Int) -> Date {
        Date(timeIntervalSince1970: Double(robotMs) / 1000 - skew)
    }
}

/// A symbol and a word for an outcome. `alert` only for a fault or a refusal, and always with the word.
struct OutcomeMark: Equatable {
    let symbol: String
    let word: String
    let alert: Bool

    static func finished() -> OutcomeMark { OutcomeMark(symbol: "checkmark.circle", word: String(localized: "Finished"), alert: false) }
    static func stopped() -> OutcomeMark { OutcomeMark(symbol: "stop.circle", word: String(localized: "Stopped"), alert: false) }
    static func cancelled() -> OutcomeMark { OutcomeMark(symbol: "xmark.circle", word: String(localized: "Cancelled"), alert: false) }
    static func fault() -> OutcomeMark { OutcomeMark(symbol: "exclamationmark.triangle", word: String(localized: "Fault"), alert: true) }
    static func refused() -> OutcomeMark { OutcomeMark(symbol: "xmark.octagon", word: String(localized: "Refused"), alert: true) }
    static func unfinished() -> OutcomeMark { OutcomeMark(symbol: "arrow.uturn.backward.circle", word: String(localized: "Left unfinished"), alert: false) }
    static func running() -> OutcomeMark { OutcomeMark(symbol: "play.circle", word: String(localized: "Running"), alert: false) }

    /// The mark of an activity (`ActivityWire.outcome`).
    static func activity(_ outcome: String) -> OutcomeMark {
        switch outcome {
        case "finished": .finished()
        case "stopped": .stopped()
        case "cancelled": .cancelled()
        case "fault": .fault()
        case "abandoned": .unfinished()
        default: .running()
        }
    }

    var label: some View {
        Label {
            Text(word)
        } icon: {
            Image(systemName: symbol)
        }
    }
}

/// The activity log: the robot's journal, newest first. Pushed from Settings. Each row: time, what happened, who did
/// it, and an outcome where the line has one. No filters yet.
struct JournalView: View {
    let client: ToqueClient
    let robotName: String
    let language: String
    let clock: RobotClock
    /// The robot's journal number. The log reloads when it moves.
    let journalSeq: Int?
    var waitingRecipeId: String? = nil

    @State private var activities: [ActivityWire] = []
    @State private var filter: JournalFilter = .all
    @State private var entries: [JournalEntry] = []
    @State private var limit = Self.pageSize
    @State private var phase: Phase = .loading
    @State private var notice: String?
    @State private var loadingOlder = false

    enum Phase: Equatable {
        case loading, loaded, empty, offline(String), failed(String)

        /// The sentence of a failure, for the notice over a list that stays on screen.
        var message: String? {
            switch self {
            case .offline(let text), .failed(let text): text
            default: nil
            }
        }
    }

    /// The robot answers at most 300 lines per call and keeps no more. Older lines are fetched by asking for more.
    static let pageSize = 50
    static let maxLines = 300

    var body: some View {
        content
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Activity log")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.background, for: .navigationBar)
            .task(id: journalSeq) { _ = await fetch(limit: limit) }
            .refreshable { _ = await fetch(limit: limit) }
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .loading where entries.isEmpty && activities.isEmpty:
            VStack(spacing: 12) {
                ProgressView().tint(Theme.secondary)
                Text("Loading…")
                    .font(.body)
                    .foregroundStyle(Theme.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .offline(let text) where entries.isEmpty && activities.isEmpty:
            stateMessage(symbol: "wifi.slash", title: String(localized: "The robot is out of reach"), detail: text)
        case .failed(let text) where entries.isEmpty && activities.isEmpty:
            stateMessage(symbol: "exclamationmark.triangle", title: String(localized: "The activity log did not load"), detail: text, retry: true)
        case .empty:
            stateMessage(symbol: "list.bullet.rectangle", title: String(localized: "Nothing yet"),
                         detail: String(localized: "Cooking on the robot and changes from this phone show up here."))
        default:
            list
        }
    }

    private var list: some View {
        List {
            if let notice {
                // The list on screen stays; only the refresh failed.
                Section {
                    Label {
                        Text(notice)
                    } icon: {
                        Image(systemName: "wifi.slash")
                    }
                    .font(.body)
                    .foregroundStyle(Theme.secondary)
                    .listRowBackground(Color.clear)
                }
            }
            Section {
                Picker("Activity log", selection: $filter) {
                    Text("All").tag(JournalFilter.all)
                    Text("Recipes").tag(JournalFilter.recipes)
                    Text("Manual cooking").tag(JournalFilter.manual)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
            }
            ForEach(activityDays, id: \.date) { day in
                Section {
                    ForEach(day.activities, id: \.id) { activity in
                        NavigationLink {
                            JournalActivityDetail(activity: activity,
                                                  entries: entries.filter { $0.activityId == activity.id && activity.id > 0 },
                                                  client: client, robotName: robotName, language: language,
                                                  clock: clock, waitingRecipeId: waitingRecipeId)
                        } label: {
                            JournalActivityRow(activity: activity, clock: clock)
                        }
                        .listRowBackground(Theme.surface)
                    }
                } header: {
                    if let date = day.date { Text(date.formatted(date: .abbreviated, time: .omitted)) }
                    else { Text("Unknown date") }
                }
            }
            if filter == .all && !unmatchedEntries.isEmpty {
                Section("Other events") {
                    ForEach(unmatchedEntries, id: \.seq) { entry in
                        JournalRow(entry: entry, language: language, robotName: robotName, clock: clock)
                            .listRowBackground(Theme.surface)
                    }
                }
            }
            if activityDays.isEmpty && (filter != .all || unmatchedEntries.isEmpty) {
                Text("Nothing yet").foregroundStyle(Theme.secondary)
                    .listRowBackground(Color.clear)
            }
            Section {
                if hasMore {
                    if loadingOlder {
                        HStack { Spacer(); ProgressView().tint(Theme.secondary); Spacer() }
                            .listRowBackground(Color.clear)
                    } else {
                        Button("Load older") {
                            Task { await loadOlder() }
                        }
                        .buttonStyle(TextAction())
                        .listRowBackground(Color.clear)
                    }
                }
            } footer: {
                if limit >= Self.maxLines {
                    Text("The robot keeps the last 300 lines.")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                }
            }
        }
        .toqueBackground()
    }

    private var unmatchedEntries: [JournalEntry] {
        let ids = Set(activities.map(\.id).filter { $0 > 0 })
        return entries.filter { !ids.contains($0.activityId) }
    }

    private var activityDays: [JournalActivityDay] {
        let filtered = activities.filter { activity in
            switch filter {
            case .all: true
            case .recipes: activity.kind == "recipe"
            case .manual: activity.kind == "manual" || activity.kind == "program"
            }
        }
        let grouped = Dictionary(grouping: filtered) { activity -> Date? in
            guard activity.startedAt > 0 else { return nil }
            return Calendar.current.startOfDay(for: clock.date(robotMs: activity.startedAt))
        }
        return grouped.map { date, activities in
            JournalActivityDay(date: date, activities: activities.sorted { $0.startedAt > $1.startedAt })
        }.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    }

    private var hasMore: Bool {
        entries.count >= limit && limit < Self.maxLines
    }

    private func stateMessage(symbol: String, title: String, detail: String, retry: Bool = false) -> some View {
        VStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.largeTitle)
                .foregroundStyle(Theme.secondary)
            Text(title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Theme.text)
                .multilineTextAlignment(.center)
            Text(detail)
                .font(.body)
                .foregroundStyle(Theme.secondary)
                .multilineTextAlignment(.center)
            if retry {
                Button("Try again") { Task { _ = await fetch(limit: limit) } }
                    .buttonStyle(TextAction())
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Loading

    /// Fetches the newest `limit` lines. The list on screen stays while it loads; a failure keeps it too and says so.
    private func fetch(limit: Int) async -> Bool {
        do {
            let page = try await client.journal(after: 0, limit: limit)
            entries = page.entries
            activities = page.activities
            notice = nil
            phase = entries.isEmpty && activities.isEmpty ? .empty : .loaded
            return true
        } catch {
            let failure = Self.phase(for: error)
            if entries.isEmpty && activities.isEmpty {
                phase = failure
            } else {
                notice = failure.message
            }
            return false
        }
    }

    private func loadOlder() async {
        guard !loadingOlder else { return }
        loadingOlder = true
        defer { loadingOlder = false }
        let next = min(limit + Self.pageSize, Self.maxLines)
        if await fetch(limit: next) {
            limit = next
        }
    }

    /// Unreachable robot is a state of its own, as on the cook screen. Anything else is a failure with a retry.
    static func phase(for error: Error) -> Phase {
        guard let error = error as? ToqueError else { return .failed(String(localized: "Something went wrong.")) }
        switch error {
        case .transport, .robotNotProven:
            return .offline(RobotText.error(error).localized)
        default:
            return .failed(RobotText.error(error).localized)
        }
    }

    // MARK: Sentences

    /// What happened, in the phone's language, from the line's kind. The robot's own text is only the fallback for a kind
    /// this build does not know.
    static func sentence(_ entry: JournalEntry, language: String) -> String {
        switch entry.kind {
        case "recipe_started": String(localized: "Recipe started")
        case "recipe_finished": String(localized: "Recipe finished")
        case "recipe_abandoned": String(localized: "Recipe stopped")
        case "recipe_sent": String(localized: "Recipe sent to the robot")
        case "recipe_removed": String(localized: "Recipe removed from the robot")
        case "recipe_launched": String(localized: "Recipe launched on the robot")
        case "step_started":
            entry.stepIndex >= 0 ? String(localized: "Step \(entry.stepIndex + 1) started") : String(localized: "Step started")
        case "step_finished":
            entry.stepIndex >= 0 ? String(localized: "Step \(entry.stepIndex + 1) finished") : String(localized: "Step finished")
        case "waiting":
            RobotText.waiting(entry.detail, language: language)?.localized ?? fallback(entry)
        case "job_started": String(localized: "Cooking started")
        case "job_finished": String(localized: "Cooking finished")
        case "job_stopped": String(localized: "Cooking stopped")
        case "job_cancelled": String(localized: "Cooking cancelled")
        case "job_fault": String(localized: "Cooking stopped by a fault")
        case "fault": String(localized: "Robot fault")
        case "paused": String(localized: "Paused")
        case "resumed": String(localized: "Resumed")
        case "temp_reached": String(localized: "Temperature reached")
        case "tare": String(localized: "Scale tared")
        case "adjusted": String(localized: "Settings changed")
        case "servings": String(localized: "Servings changed")
        case "appearance": String(localized: "Appearance changed")
        case "schedule_armed": String(localized: "Scheduled start set")
        case "schedule_disarmed": String(localized: "Scheduled start removed")
        case "schedule_fired": String(localized: "Scheduled start began")
        case "schedule_refused": String(localized: "Scheduled start refused")
        default: fallback(entry)
        }
    }

    private static func fallback(_ entry: JournalEntry) -> String {
        entry.text.isEmpty ? String(localized: "Activity") : entry.text
    }

    /// Who did it: this phone, another phone by its name, or the robot.
    static func actor(_ entry: JournalEntry, robotName: String) -> String {
        let origin = entry.origin
        if origin.kind == "phone" {
            if origin.isSelf { return String(localized: "This phone") }
            return origin.name.isEmpty ? String(localized: "Phone") : origin.name
        }
        return robotName.isEmpty ? String(localized: "Robot") : robotName
    }

    /// The outcome, for the lines that have one.
    static func outcome(_ entry: JournalEntry) -> OutcomeMark? {
        switch entry.kind {
        case "recipe_finished", "job_finished": .finished()
        case "recipe_abandoned", "job_stopped": .stopped()
        case "job_cancelled": .cancelled()
        case "job_fault", "fault": .fault()
        case "schedule_refused": .refused()
        default: nil
        }
    }

    /// Today's lines by time, older ones with their day.
    static func timeText(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) {
            return date.formatted(date: .omitted, time: .shortened)
        }
        return date.formatted(.dateTime.day().month().hour().minute())
    }
}

/// One journal line: time, the sentence, then who and the outcome. Its state is a word, never colour alone.
struct JournalRow: View {
    let entry: JournalEntry
    let language: String
    let robotName: String
    let clock: RobotClock

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(entry.at > 0 ? JournalView.timeText(clock.date(robotMs: entry.at)) : "–")
                .font(.footnote)
                .foregroundStyle(Theme.secondary)
            Text(JournalView.sentence(entry, language: language))
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 12) { detailViews }
                VStack(alignment: .leading, spacing: 4) { detailViews }
            }
            .font(.subheadline)
            .foregroundStyle(Theme.secondary)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var detailViews: some View {
        Text(JournalView.actor(entry, robotName: robotName))
        if let outcome = JournalView.outcome(entry) {
            outcome.label
                .foregroundStyle(outcome.alert ? Theme.alert : Theme.secondary)
                .fontWeight(.semibold)
        }
    }
}
