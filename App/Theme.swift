import SwiftUI

/// The palette and type of the phone app (docs/COMPANION-IOS-PLAN.md §9). Dark first; amber is for actions and progress only.
enum Theme {
    static let background = Color(hex: 0x111110)
    static let surface = Color(hex: 0x242320)
    /// The unfilled part of the ring and the disabled primary fill. Not a text colour.
    static let track = Color(hex: 0x2E2D2A)
    static let control = Color(hex: 0x393631)
    static let controlBorder = Color(hex: 0x91887B)
    static let disabledFill = Color(hex: 0x292724)
    static let disabledText = Color(hex: 0xA29B91)
    static let text = Color(hex: 0xEDE9E3)
    /// Labels and secondary text on dark surfaces.
    static let secondary = Color(hex: 0xC0BAB1)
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
            .foregroundStyle(isEnabled ? Theme.background : Theme.disabledText)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(isEnabled ? Theme.accent : Theme.disabledFill, in: RoundedRectangle(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(isEnabled ? Color.clear : Theme.controlBorder.opacity(0.65), lineWidth: 1)
            }
            .opacity(configuration.isPressed ? 0.85 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 16))
    }
}

/// A clearly outlined secondary action. Compact controls use the same palette and shape.
struct TextAction: ButtonStyle {
    var compact = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(isEnabled ? Theme.text : Theme.disabledText)
            .multilineTextAlignment(.center)
            .padding(.horizontal, compact ? 12 : 16)
            .padding(.vertical, 8)
            .frame(minWidth: 44, maxWidth: compact ? nil : .infinity, minHeight: 44)
            .background(isEnabled ? Theme.control : Theme.disabledFill, in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Theme.controlBorder.opacity(isEnabled ? 1 : 0.45), lineWidth: 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: 12))
            .opacity(configuration.isPressed ? 0.8 : 1)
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
