import Foundation

/// What a follower reports. `.state` only on a revision change, like the Android client.
public enum StateEvent: Equatable, Sendable {
    case state(StateWire)
    /// The robot answered again after a failure.
    case reachable
    /// The robot stopped answering (reported once, until it answers again).
    case unreachable(ToqueError)
    /// The token was refused: the phone was removed on the robot. The stream then ends.
    case unauthorized
}

/// Follows the robot's state with long polls (`GET /api/state?since=N&wait=S&replace=1`).
///
/// Foreground only: the loop lives in the task that consumes `events()`, and ends when that task is cancelled or
/// the stream is dropped. The pacing is the Android one: 20 s wait; backoff 1, 2, 4, 8 then 15 s; after 3 network
/// failures in a row, and then every 4, `locate` is asked for a new address.
public struct StateFollower: Sendable {
    public static let defaultWait = 20
    public static let relocateAfter = 3

    public let client: ToqueClient
    public let wait: Int
    public let quiet: Bool
    /// Returns the robot's new host after repeated failures, or nil. Typically an address-discovery routine.
    public let locate: (@Sendable () async -> String?)?

    public init(client: ToqueClient, wait: Int = StateFollower.defaultWait, quiet: Bool = false,
                locate: (@Sendable () async -> String?)? = nil) {
        self.client = client
        self.wait = wait
        self.quiet = quiet
        self.locate = locate
    }

    /// Delay before the next try after `failures` failures in a row: 1 s, 2 s, 4 s, 8 s, then 15 s.
    public static func backoffMilliseconds(failures: Int) -> Int {
        min(1_000 << min(max(failures - 1, 0), 4), 15_000)
    }

    /// The stream of events. Cancelling the consuming task stops the loop.
    public func events() -> AsyncStream<StateEvent> {
        AsyncStream { continuation in
            let task = Task { await run(continuation) }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func run(_ out: AsyncStream<StateEvent>.Continuation) async {
        var since: Int?
        var reachable = true
        var failures = 0
        while !Task.isCancelled {
            do {
                let state = try await client.state(since: since, wait: wait, quiet: quiet, replace: true)
                if !reachable {
                    reachable = true
                    out.yield(.reachable)
                }
                failures = 0
                if since == nil || state.revision != since {
                    out.yield(.state(state))
                }
                since = state.revision
            } catch let error as ToqueError {
                if Task.isCancelled { break }
                if error.isUnauthorized {
                    out.yield(.unauthorized)
                    break
                }
                failures += 1
                // An HTTP error keeps the revision; a network error or a failed proof starts over.
                var networkFailure = true
                if case .http = error { networkFailure = false }
                if networkFailure { since = nil }
                if reachable {
                    reachable = false
                    out.yield(.unreachable(error))
                }
                if networkFailure, let locate, failures >= Self.relocateAfter,
                   (failures - Self.relocateAfter) % 4 == 0, let host = await locate() {
                    await client.retarget(host: host)
                    continue
                }
                try? await Task.sleep(for: .milliseconds(Self.backoffMilliseconds(failures: failures)))
            } catch {
                break
            }
        }
        out.finish()
    }
}
