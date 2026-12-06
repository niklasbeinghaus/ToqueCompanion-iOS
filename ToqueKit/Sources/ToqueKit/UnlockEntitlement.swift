import Foundation

/// The decision behind "this phone may command the robot": a verified, unrevoked purchase of the unlock product.
/// Pure, so it can be tested with no StoreKit. The app feeds it the verified entitlements it reads from StoreKit
/// (`Transaction.currentEntitlements`, unverified results left out) and acts on the answer.
public enum UnlockEntitlement {
    /// The App Store product that unlocks commands.
    public static let productID = "app.toque.companion.unlock"

    /// One verified entitlement: the product it is for, and when it was revoked (nil while it stands).
    public struct Record: Equatable, Sendable {
        public var productID: String
        public var revocationDate: Date?

        public init(productID: String, revocationDate: Date?) {
            self.productID = productID
            self.revocationDate = revocationDate
        }
    }

    /// True when one record is the unlock product and has not been revoked. No records: false.
    public static func isUnlocked(_ records: [Record]) -> Bool {
        records.contains { $0.productID == productID && $0.revocationDate == nil }
    }
}
