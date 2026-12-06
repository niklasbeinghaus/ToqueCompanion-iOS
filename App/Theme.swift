import SwiftUI

/// The palette and type of the phone app (docs/COMPANION-IOS-PLAN.md §9). Dark first; amber is for actions and progress only.
enum Theme {
    static let background = Color(hex: 0x111110)
    static let surface = Color(hex: 0x1C1B19)
    /// The unfilled part of the ring and the disabled primary fill. Not a text colour.
    static let track = Color(hex: 0x2E2D2A)
    static let text = Color(hex: 0xEDE9E3)
    /// Labels and secondary lines. 6.5:1 on the background.
    static let secondary = Color(hex: 0x9A968F)
    static let accent = Color(hex: 0xF2A93B)
    /// Refusals only, always with an icon and a word.
    static let alert = Color(hex: 0xF2857A)
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255)
    }
}

/// The one primary action: a 56 pt amber pill. Disabled it turns grey, and the reason is printed under it by the screen.
struct PrimaryPill: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.title3.weight(.semibold))
            .foregroundStyle(isEnabled ? Theme.background : Theme.secondary)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(isEnabled ? Theme.accent : Theme.track, in: Capsule())
            .opacity(configuration.isPressed ? 0.85 : 1)
            .contentShape(Capsule())
    }
}

/// A secondary action as text, with a 44 pt hit area and no decoration.
struct TextAction: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .foregroundStyle(isEnabled ? Theme.secondary : Theme.track)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

extension View {
    /// Dark background for Form and List screens.
    func toqueBackground() -> some View {
        self
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .foregroundStyle(Theme.text)
    }
}
