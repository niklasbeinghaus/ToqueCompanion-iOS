import ActivityKit
import AppIntents
import Foundation
import ToqueKit

/// The Resume button of the Live Activity, shown while the cooking is paused. Same rules as `PauseRobotIntent`:
/// it runs in the app's process, and a refusal is shown on the activity, not thrown.
public struct ResumeRobotIntent: LiveActivityIntent {
    public static let title: LocalizedStringResource = "Resume cooking"

    public init() {}

    public func perform() async throws -> some IntentResult {
        guard let pairing = PairingStore.load() else {
            await PauseRobotIntent.updateActivities(command: nil, commandSucceeded: false,
                                                    notice: RobotText.error(.notPaired).localized)
            return .result()
        }
        await PauseRobotIntent.run(.resume, client: ToqueClient(config: pairing.config))
        return .result()
    }
}
