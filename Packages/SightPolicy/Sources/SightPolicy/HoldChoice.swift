// SPDX-License-Identifier: Apache-2.0

/// What the person can answer to a hold (SCP-7, policy-engine §6), in the order they are listed.
public enum HoldChoice: String, Sendable, Codable, Hashable, CaseIterable {
    /// Its flows are dropped, and so are the program's retries for a time (`KeptStops`). The policy does not change.
    case keepStopped
    /// The flows the prompt had drawn on this hold go through, and nothing else. The next one is held again, and one
    /// that joined after the prompt was drawn stays held.
    case allowOnce
    /// They go through, and so does this session's next flow to the same destination, until the session ends.
    case allowForSession
    /// They go through, and the destination joins the actor's May reach list for the project.
    case addToScope

    /// The choices that would change the outcome for this flow, with `waiting` flows on its hold. Keep stopped always
    /// does. Allow once needs a flow that still waits; the last two need a policy that would let the next flow through.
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
