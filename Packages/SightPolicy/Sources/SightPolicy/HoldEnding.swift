// SPDX-License-Identifier: Apache-2.0

/// How a hold ended. There is no other way: no change to the policy but a pause ends a hold that waits, and none waits
/// longer than the cap (policy-engine §6).
public enum HoldEnding: Sendable, Hashable, Codable {
    /// The person chose Keep stopped.
    case keptStopped
    /// The person chose Allow once.
    case allowedOnce
    /// The person chose Allow for this session, which gave this grant.
    case allowedForSession(GrantID)
    /// The person chose Add to scope.
    case addedToScope
    /// The person paused the actor, or all agents, while it waited.
    case stoppedByPause
    /// Nobody answered in time, so the default applied.
    case timedOut(PolicySettings.TimeoutVerdict)
    /// The app was not connected, so there was nobody to ask and the default applied at once.
    case noApp(PolicySettings.TimeoutVerdict)
    /// As many holds as may wait were waiting already, so the default applied at once.
    case noRoom(PolicySettings.TimeoutVerdict)

    /// The verdict its flows get.
    public var verdict: Verdict {
        switch self {
        case .keptStopped, .stoppedByPause, .timedOut(.stop), .noApp(.stop), .noRoom(.stop): .stop
        case .allowedOnce, .allowedForSession, .addedToScope, .timedOut(.pass), .noApp(.pass), .noRoom(.pass): .pass
        }
    }
}
