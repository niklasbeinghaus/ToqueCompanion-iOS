import XCTest
@testable import ToqueKit

final class UnlockEntitlementTests: XCTestCase {
    private let other = "app.toque.companion.other"

    func testMatchingUnrevokedPurchaseUnlocks() {
        XCTAssertTrue(UnlockEntitlement.isUnlocked([.init(productID: UnlockEntitlement.productID, revocationDate: nil)]))
    }

    func testWrongProductDoesNotUnlock() {
        XCTAssertFalse(UnlockEntitlement.isUnlocked([.init(productID: other, revocationDate: nil)]))
    }

    func testRevokedPurchaseDoesNotUnlock() {
        let revoked = UnlockEntitlement.Record(productID: UnlockEntitlement.productID,
                                                revocationDate: Date(timeIntervalSince1970: 1_000))
        XCTAssertFalse(UnlockEntitlement.isUnlocked([revoked]))
    }

    func testNoEntitlementDoesNotUnlock() {
        XCTAssertFalse(UnlockEntitlement.isUnlocked([]))
    }

    func testOneValidRecordAmongOthersUnlocks() {
        let revoked = UnlockEntitlement.Record(productID: UnlockEntitlement.productID,
                                                revocationDate: Date(timeIntervalSince1970: 1_000))
        let records = [revoked, .init(productID: other, revocationDate: nil),
                       .init(productID: UnlockEntitlement.productID, revocationDate: nil)]
        XCTAssertTrue(UnlockEntitlement.isUnlocked(records))
    }
}
