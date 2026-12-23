// SPDX-License-Identifier: Apache-2.0

/// How a hold ended. There is no other way: no change to the policy but a pause ends a hold that waits, and none waits
/// longer than the cap (policy-engine §6). What a hold that nobody answered becomes is in its terms (`HoldTerms`).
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
    /// Nobody answered in time.
    case timedOut(PolicySettings.TimeoutVerdict)
    /// The app was not connected, so there was nobody to ask and it ended at once.
    case noApp(PolicySettings.TimeoutVerdict)
    /// As many holds as may wait, in all or for one actor, were waiting already, so it ended at once.
    case noRoom(PolicySettings.TimeoutVerdict)

    /// The verdict its flows get.
    public var verdict: Verdict {
        switch self {
        case .keptStopped, .stoppedByPause, .timedOut(.stop), .noApp(.stop), .noRoom(.stop): .stop
        case .allowedOnce, .allowedForSession, .addedToScope, .timedOut(.pass), .noApp(.pass), .noRoom(.pass): .pass
        }
    }

    /// Whether the person ended it themselves, by an answer or by a pause.
    var isPersons: Bool {
        switch self {
        case .keptStopped, .allowedOnce, .allowedForSession, .addedToScope, .stoppedByPause: true
        case .timedOut, .noApp, .noRoom: false
        }
    }
}
