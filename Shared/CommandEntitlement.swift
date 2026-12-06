import Foundation
import StoreKit
import ToqueKit

/// The one purchase that lets this phone command the robot: pause, resume, stop, cook by hand, adjust, tare, send
/// a recipe, clear. Watching the robot is always free. This is the only place that decides it, for the app, the
/// Live Activity buttons and the App Intents alike (the widget and the intents compile this file too).
///
/// StoreKit is the truth: nothing is stored here. `Transaction.currentEntitlements` reads the device's own record, so
/// the answer comes without a network round trip. A store that cannot be reached never revokes an earlier purchase.
enum CommandEntitlement {
    static let productID = "app.toque.companion.unlock"

    /// What an intent or the Live Activity answers while the phone is locked. Said, never silent.
    static var lockedSentence: String {
        UIText.text("Toque Companion is not unlocked yet.").localized
    }

    /// True when a verified, unrevoked purchase of the unlock exists on this device (including Family Sharing).
    static func isUnlocked() async -> Bool {
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               transaction.productID == productID,
               transaction.revocationDate == nil {
                return true
            }
        }
        return false
    }
}
