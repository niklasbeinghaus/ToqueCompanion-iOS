import Foundation
import Observation
import ToqueKit

/// Owns the stored pairing and the live model built from it.
@MainActor
@Observable
final class AppModel {
    private(set) var pairing: StoredPairing?
    private(set) var live: LiveModel?
    var storeError: String?
    /// The phone's own shopping list. Local: it needs no robot and survives a forgotten robot.
    let shopping = ShoppingListStore()
    /// The device-local recipe cache with pending favourite changes. Local: it survives a robot out of reach.
    let recipes = RecipeCache()
    /// The one-time unlock that lets this phone command the robot. Watching is free without it.
    let purchase = PurchaseModel()

    init() {
        NudgePresenter.install()
        purchase.onChange = { [weak self] in self?.live?.refreshActivity() }
        setPairing(PairingStore.load())
        // Screenshot-only (see ScreenshotDemo): `-demoPhase` opens the demo at a fixed state, even when a robot is
        // paired, because App Store screenshots are captured without tapping. The demo banner still says it is a demo,
        // and no launch without the argument reaches this branch.
        if let clock = ScreenshotDemo.clock() {
            live = LiveModel(demo: DemoCook.Texts.localized, purchase: purchase, clock: clock)
        }
    }

    /// Stores a pairing that has passed `prove`. Nothing is stored before that.
    func save(_ pairing: StoredPairing) {
        do {
            try PairingStore.save(pairing)
            storeError = nil
            setPairing(pairing)
        } catch {
            storeError = String(localized: "Could not save the pairing in the Keychain.")
        }
    }

    /// Keeps the name the robot gave this phone, so "This phone" shows it after a restart.
    func storePhoneName(_ name: String) {
        guard var updated = pairing else { return }
        updated.phoneName = name
        do {
            try PairingStore.save(updated)
            storeError = nil
            pairing = updated
        } catch {
            storeError = String(localized: "Could not save the pairing in the Keychain.")
        }
    }

    /// "Forget this robot": stops following, removes the nudges still waiting for this robot, and clears the Keychain.
    /// Recipes, settings and the activity log stay on the robot, and the robot keeps this phone listed until it is
    /// removed there. The shopping list is local and stays.
    func forget() {
        // Best effort: the robot drops this phone from its list. A failure does not keep the pairing.
        let api = live?.api
        Task { _ = try? await api?.forgetThisPhone() }
        live?.cancelNudges()
        live?.stop()
        PairingStore.delete()
        setPairing(nil)
    }

    /// Called when the robot refuses the token (the phone was removed on the robot).
    func removedOnRobot() {
        forget()
        storeError = String(localized: "The robot no longer accepts this phone. Pair again.")
    }

    /// Starts the demo cook: a self-running cook on this phone, with no robot. Only offered while nothing is paired,
    /// so a real robot and the demo never share the screen.
    func startDemo() {
        guard pairing == nil else { return }
        live?.stop()
        live = LiveModel(demo: DemoCook.Texts.localized, purchase: purchase)
    }

    /// Leaves the demo: its Live Activity ends with it, and the pairing screen comes back.
    func endDemo() {
        live?.stop()
        live = nil
    }

    private func setPairing(_ pairing: StoredPairing?) {
        // A pairing that is replaced or forgotten takes its Live Activity and its recipe pictures with it.
        // At launch there is no previous pairing, so a card and the disk cache from the last run are kept.
        if self.pairing != nil {
            live?.endActivities()
            RecipeImageLoader.shared.clear()
            recipes.clearAll()
        }
        self.pairing = pairing
        live?.cancelNudges()
        live?.stop()
        live = pairing.map { LiveModel(pairing: $0, purchase: purchase, onUnauthorized: { [weak self] in self?.removedOnRobot() }) }
    }
}
