import SwiftUI
import ToqueKit

/// The sentences for changing the robot's look and this phone's name. A `busy` answer (409) means the robot is
/// cooking, or has a screen open: one sentence for both, so the owner knows to try again later.
enum RobotSettingsText {
    static var busy: String {
        String(localized: "The robot is cooking. Try again when it has finished.")
    }

    static func refusal(_ error: ToqueError) -> String {
        if case .http(_, "busy", _) = error { return busy }
        return RobotText.error(error).localized
    }

    /// The sentence for a refused permission (`can.setAppearance`, `can.renamePhone`).
    static func permission(_ permission: Permission) -> String {
        if permission.code == "busy" { return busy }
        return RobotText.permission(code: permission.code, reason: permission.reason).localized
    }

    /// "#RRGGBB" as a colour; nil for an empty or malformed value (an older robot).
    static func color(_ hex: String) -> Color? {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        return Color(hex: value)
    }
}

/// The five colours offered as swatches, by name. The robot's own colour is always shown, even when it is not one
/// of these. Only offered to a robot that takes any colour of its wheel (`robot.anyAccent`).
enum AccentChoice: CaseIterable {
    case orange, yellow, green, blue, violet

    var hex: String {
        switch self {
        case .orange: "#FF8A3D"
        case .yellow: "#E8D44D"
        case .green: "#8BD85F"
        case .blue: "#4FC3F7"
        case .violet: "#B48CFF"
        }
    }

    var name: String {
        switch self {
        case .orange: String(localized: "Orange")
        case .yellow: String(localized: "Yellow")
        case .green: String(localized: "Green")
        case .blue: String(localized: "Blue")
        case .violet: String(localized: "Violet")
        }
    }

    var color: Color { RobotSettingsText.color(hex) ?? Theme.track }
}

/// The "Robot settings" group: the robot's colour and theme as read-only rows. Changing them is one screen, reached from
/// the group. A robot that reports neither colour nor theme (before 0.8.0) gets no group.
struct RobotLookSection: View {
    let live: LiveModel
    let robot: RobotWire

    private var hasAccent: Bool { RobotSettingsText.color(robot.accent) != nil }
    private var hasTheme: Bool { robot.theme == "dark" || robot.theme == "light" }

    var body: some View {
        if hasAccent || hasTheme {
            Section {
                if hasAccent {
                    LabeledContent("Colour") {
                        HStack(spacing: 10) {
                            Circle()
                                .fill(RobotSettingsText.color(robot.accent) ?? Theme.track)
                                .frame(width: 22, height: 22)
                            Text(robot.accent)
                        }
                    }
                }
                if hasTheme {
                    LabeledContent("Theme") {
                        Text(robot.theme == "light" ? String(localized: "Light") : String(localized: "Dark"))
                    }
                }
                NavigationLink {
                    AppearanceView(live: live)
                } label: {
                    Text("Appearance")
                }
            } header: {
                Text("Robot settings")
            }
        }
    }
}

/// Changes the robot's colour and theme from this phone: swatches for the colour (only for a robot that takes any colour
/// of its wheel), Dark or Light for the theme. Each change is one command; the robot refuses it while it is cooking.
struct AppearanceView: View {
    let live: LiveModel
    @State private var sending = false
    @State private var refusal: String?
    @Environment(PurchaseModel.self) private var purchase
    @State private var unlock = UnlockPrompt()

    private var robot: RobotWire? { live.state?.robot }
    private var permission: Permission? { live.state?.can.setAppearance }
    private var allowed: Bool { (permission?.allowed ?? false) && !sending }
    private var hasAccent: Bool { robot.map { RobotSettingsText.color($0.accent) != nil } ?? false }
    private var hasTheme: Bool { robot.map { $0.theme == "dark" || $0.theme == "light" } ?? false }

    var body: some View {
        Form {
            if let robot {
                if hasAccent && robot.anyAccent {
                    Section {
                        swatches(current: robot.accent)
                    } header: {
                        Text("Colour")
                    }
                }
                if hasTheme {
                    Section {
                        Picker("Theme", selection: Binding(get: { robot.theme }, set: { apply(theme: $0) })) {
                            Text("Dark").tag("dark")
                            Text("Light").tag("light")
                        }
                        .disabled(!allowed)
                    } header: {
                        Text("Theme")
                    } footer: {
                        if hasAccent && !robot.anyAccent {
                            Text("This robot only takes its own colours, so only the theme can be changed from this phone.")
                        }
                    }
                }
            }
            if let permission, !permission.allowed {
                Section {
                    Label(RobotSettingsText.permission(permission), systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Theme.alert)
                }
            }
            if !purchase.canCommand, hasAccent || hasTheme {
                Section {
                    LockNote { unlock.presented = true }
                }
            }
            if let refusal {
                Section {
                    Label(refusal, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Theme.alert)
                }
            }
        }
        .toqueBackground()
        .navigationTitle("Appearance")
        .navigationBarTitleDisplayMode(.inline)
        .unlockSheet(unlock)
    }

    private func swatches(current: String) -> some View {
        HStack(spacing: 4) {
            ForEach(AccentChoice.allCases, id: \.self) { choice in
                let selected = current.uppercased() == choice.hex
                Button {
                    apply(accent: choice.hex)
                } label: {
                    ZStack {
                        Circle()
                            .fill(choice.color)
                            .frame(width: 30, height: 30)
                        if selected {
                            Circle()
                                .strokeBorder(Theme.text, lineWidth: 3)
                                .frame(width: 38, height: 38)
                        }
                    }
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!allowed)
                .opacity(allowed ? 1 : 0.4)
                .accessibilityLabel(choice.name)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private func apply(accent: String? = nil, theme: String? = nil) {
        guard allowed else { return }
        unlock.command(unlocked: purchase.canCommand) {
            sending = true
            refusal = nil
            Task {
                refusal = await live.setAppearance(accent: accent, theme: theme)
                sending = false
            }
        }
    }
}
