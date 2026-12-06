import Foundation
import Observation
import StoreKit
import UIKit

/// The one-time unlock (`CommandEntitlement.productID`). Free to watch; paid once to command. StoreKit 2 only: no
/// receipt server, no licence key, nothing persisted here. The answer is `unlocked`, read from StoreKit's entitlements.
@MainActor
@Observable
final class PurchaseModel {
    /// The one predicate for "may this phone command the robot". Every call site consults this, through `UnlockPrompt`.
    var canCommand: Bool { unlocked }

    private(set) var unlocked = false
    /// Nil until the store has answered with the product, or when it cannot be reached.
    private(set) var product: Product?
    /// True while the product is being fetched. Starts true, because the first fetch runs at launch.
    private(set) var loadingProduct = true
    private(set) var purchasing = false
    /// The last outcome in words, shown under the Restore and Buy buttons. Nil when there is nothing to say.
    private(set) var message: String?
    /// Called after the unlock state changed, so the Live Activity can drop or show its buttons at once.
    var onChange: (@MainActor () -> Void)?

    private var updates: Task<Void, Never>?

    init() {
        // Transactions that arrive outside a purchase flow (Family Sharing, a restore on another device, a refund).
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                guard let self else { return }
                if case .verified(let transaction) = result {
                    await transaction.finish()
                }
                await self.refresh()
            }
        }
        Task { await refresh(); await loadProduct() }
    }

    /// Re-reads StoreKit's entitlements. A failure keeps the last known answer; nothing here locks anyone out.
    func refresh() async {
        let now = await CommandEntitlement.isUnlocked()
        guard now != unlocked else { return }
        unlocked = now
        onChange?()
    }

    /// Fetches the product. Nil afterwards when the store cannot be reached or does not list the product.
    func loadProduct() async {
        loadingProduct = true
        defer { loadingProduct = false }
        do {
            product = try await Product.products(for: [CommandEntitlement.productID]).first
        } catch {
            product = nil
        }
    }

    /// Buys the unlock. Returns true when it is now unlocked (the caller then runs the action it was holding).
    func purchase() async -> Bool {
        if product == nil { await loadProduct() }
        guard let product else {
            message = String(localized: "The App Store could not be reached. Try again later.")
            return false
        }
        purchasing = true
        defer { purchasing = false }
        do {
            switch try await product.purchase() {
            case .success(let result):
                guard case .verified(let transaction) = result else {
                    message = String(localized: "The purchase could not be verified. Nothing was charged to you.")
                    return false
                }
                await transaction.finish()
                await refresh()
                message = nil
                return unlocked
            case .pending:
                message = String(localized: "The purchase is waiting for approval. It unlocks once it goes through.")
                return false
            case .userCancelled:
                message = nil
                return false
            @unknown default:
                message = String(localized: "The purchase did not go through.")
                return false
            }
        } catch {
            message = String(localized: "The purchase did not go through.")
            return false
        }
    }

    /// Opens Apple's offer-code redemption sheet. Success: StoreKit's entitlements are read again, so the unlock applies
    /// at once, without a relaunch; the sheet does not say which code was used, and nothing here needs to know. A user
    /// cancel changes nothing. A failure leaves one plain sentence in `message`; the code itself is never shown or kept.
    func redeemCode() async {
        guard let scene = Self.foregroundScene() else {
            message = String(localized: "The code could not be redeemed. Try again later.")
            return
        }
        do {
            try await Self.presentRedeemSheet(in: scene)
        } catch StoreKitError.userCancelled {
            return
        } catch {
            message = String(localized: "The code could not be redeemed. Try again later.")
            return
        }
        // The sheet returned without an error: the entitlements decide. Nothing redeemed means nothing changes.
        await refresh()
        if unlocked { message = nil }
    }

    @MainActor
    private static func foregroundScene() -> UIWindowScene? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
    }

    /// The scene variant of Apple's sheet. Deprecated from iOS 27 in favour of `presentOfferCodeRedeemSheet(from:options:)`,
    /// which needs a view controller; the deployment target (18) still needs this one.
    @MainActor
    private static func presentRedeemSheet(in scene: UIWindowScene) async throws {
        try await AppStore.presentOfferCodeRedeemSheet(in: scene)
    }

    /// Asks the App Store for this Apple ID's purchases again (a new phone, a reinstall). Says so when none is found.
    func restore() async {
        purchasing = true
        defer { purchasing = false }
        do {
            try await AppStore.sync()
            await refresh()
            message = unlocked ? nil : String(localized: "No purchase to restore was found for this Apple ID.")
        } catch {
            // Offline: the device's own record still stands, so an earlier purchase stays unlocked.
            await refresh()
            message = unlocked ? nil : String(localized: "The App Store could not be reached. Try again later.")
        }
    }
}
