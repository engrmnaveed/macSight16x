// SPDX-License-Identifier: Apache-2.0

/// What the person can answer to a hold (SCP-7, policy-engine §6), in the order they are listed.
public enum HoldChoice: String, Sendable, Codable, Hashable, CaseIterable {
    /// Its flows are dropped, and so are the program's retries for a time (`KeptStops`). The policy does not change.
    case keepStopped
    /// The flows the prompt had drawn on this hold go through, and nothing else. The next one is held again, and one
    /// that joined after the prompt was drawn stays held.
    case allowOnce
    /// They go through, and so does this session's next flow to the same destination, until the session ends or for
    /// 24 hours.
    case allowForSession
    /// They go through, and the destination joins the actor's May reach list for the project.
    case addToScope

    /// The choices a hold offers, with `waiting` flows on it, as far as the hold itself tells: Keep stopped always;
    /// Allow once while a flow still waits; and each of the last two where a grant or an entry can name the destination
    /// and is not one that what held the flow comes before (`HoldReach`). Nothing here reads the policy. So where the
    /// session's project or the sessions around it are not all known, another of the agent's scopes can still hold the
    /// next flow after an Add to scope (policy-engine §6).
    static func offered(for held: HeldFlow, waiting: Int) -> [HoldChoice] {
        let reach = held.reach
        return allCases.filter { choice in
            switch choice {
            case .keepStopped: true
            case .allowOnce: waiting > 0
            case .allowForSession: reach.sessionGrant != nil
            case .addToScope: reach.mayReach != nil
            }
        }
    }
}
