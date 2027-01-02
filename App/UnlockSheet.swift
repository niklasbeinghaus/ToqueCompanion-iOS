import SwiftUI

/// Holds the one action a locked tap is waiting for. A view that has gated controls keeps one of these in `@State`,
/// attaches `.unlockSheet(_:)`, and wraps each command in `command(unlocked:_:)`. Unlocked, the action runs at once;
/// locked, the single sheet opens and the action runs as soon as the purchase succeeds: no second tap.
@MainActor
@Observable
final class UnlockPrompt {
    var presented = false
    private var pending: (() -> Void)?

    /// The one call site rule: `unlocked` is `PurchaseModel.canCommand`, read at the tap.
    func command(unlocked: Bool, _ action: @escaping () -> Void) {
        if unlocked {
            action()
            return
        }
        pending = action
        presented = true
    }

    /// Called once the purchase succeeded: runs the held action, if any.
    func completed() {
        presented = false
        let action = pending
        pending = nil
        action?()
    }

    /// The sheet was closed without a purchase: the held action is dropped, nothing is sent.
    func dismissed() {
        pending = nil
    }
}

extension View {
    /// Presents the one unlock sheet for `prompt`. Attach it to the view that owns the prompt, so the sheet is not
    /// nested under another sheet of the same view.
    func unlockSheet(_ prompt: UnlockPrompt) -> some View {
        modifier(UnlockSheetModifier(prompt: prompt))
    }
}

private struct UnlockSheetModifier: ViewModifier {
    @Bindable var prompt: UnlockPrompt
    @Environment(PurchaseModel.self) private var purchase

    func body(content: Content) -> some View {
        content.sheet(isPresented: $prompt.presented, onDismiss: { prompt.dismissed() }) {
            UnlockSheet(prompt: prompt)
                .environment(purchase)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
    }
}

/// The one sheet: what the purchase does, the price, Buy, Restore and the privacy page. Nothing else, no countdown.
struct UnlockSheet: View {
    let prompt: UnlockPrompt
    @Environment(PurchaseModel.self) private var purchase
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Unlock to control the robot")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(Theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Watching the robot stays free. Pausing, resuming, stopping, cooking by hand, adjusting, tare and sending recipes from this phone need one purchase. It is paid once: no subscription, no trial.")
                        .font(.body)
                        .foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button {
                        Task {
                            if await purchase.purchase() { prompt.completed() }
                        }
                    } label: {
                        Text(buyTitle)
                    }
                    .buttonStyle(PrimaryPill())
                    .disabled(purchase.product == nil || purchase.purchasing)
                    if purchase.product == nil, !purchase.loadingProduct {
                        Text("The price could not be loaded. Check your connection and try again.")
                            .font(.body)
                            .foregroundStyle(Theme.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Retry") {
                            Task { await purchase.loadProduct() }
                        }
                        .buttonStyle(TextAction())
                    }
                    if let message = purchase.message {
                        Text(message)
                            .font(.body)
                            .foregroundStyle(Theme.alert)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button("Have a code? Redeem it", systemImage: "ticket") {
                        Task { await purchase.redeemCode() }
                    }
                    .buttonStyle(TextAction())
                    .disabled(purchase.purchasing)
                    Button("Restore purchase", systemImage: "arrow.clockwise") {
                        Task {
                            await purchase.restore()
                            if purchase.unlocked { prompt.completed() }
                        }
                    }
                    .buttonStyle(TextAction())
                    .disabled(purchase.purchasing)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) { privacyButton; dismissButton }
                        VStack(spacing: 12) { privacyButton; dismissButton }
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Unlock")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .toolbarBackground(Theme.background, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
        }
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
        .onChange(of: purchase.unlocked) { _, unlocked in
            if unlocked { prompt.completed() }
        }
    }

    private var privacyButton: some View {
        Button("Privacy", systemImage: "hand.raised") { openURL(LegalLinks.privacy) }
            .buttonStyle(TextAction())
    }

    private var dismissButton: some View {
        Button("Not now") { dismiss() }
            .buttonStyle(TextAction())
    }

    /// "Unlock for €4.99" with the price the App Store shows. Until then the button says why it is off.
    private var buyTitle: String {
        if let product = purchase.product {
            return String(localized: "Unlock for \(product.displayPrice)")
        }
        if purchase.loadingProduct { return String(localized: "Fetching the price…") }
        return String(localized: "Price unavailable")
    }
}

/// The one calm line where a locked action is offered: why it is off, and the single Unlock action. Shown once per
/// screen, and only when the robot itself would allow the action.
struct LockNote: View {
    let onUnlock: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Controlling the robot from this phone is locked.")
                .font(.body)
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Unlock", systemImage: "lock.open", action: onUnlock)
                .buttonStyle(TextAction())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
