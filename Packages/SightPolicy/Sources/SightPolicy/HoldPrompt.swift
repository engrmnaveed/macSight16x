// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What the one hold prompt shows (C1): the hold it asks about and what the person can answer.
///
/// It can name the site a browser's hold is about, for as long as the hold waits, so that the person can decide. It is
/// not `Codable`: nothing of it is stored.
public struct HoldPrompt: Sendable, Equatable {
    /// The hold it asks about. An allowing answer covers this hold's session and no other.
    public let hold: HoldID

    /// Its first flow, which stands for them all.
    public let first: HeldFlow

    /// How many flows wait on it.
    public let flowsWaiting: Int

    /// The other holds of the same actor and destination: other sessions of the agent, or flows past the most one hold
    /// takes. Keep stopped covers them too.
    public let alsoWaiting: [HoldID]

    /// The steady reading it ends at if nobody answers.
    public let deadline: Int64

    /// The choices that would change the outcome. `HoldQueue.resolve` refuses any other.
    public let choices: [HoldChoice]

    /// The change to the policy a choice makes, or `nil` if it makes none: Keep stopped, Allow once and a choice the
    /// prompt does not offer.
    ///
    /// - Parameters:
    ///   - grant: The identifier a grant gets.
    ///   - moment: When the person chose.
    ///   - newScope: The identifier a scope gets if the actor has none for the project.
    ///   - preset: The preset the actor starts on if it has no scope at all.
    public func change(
        for choice: HoldChoice,
        grant: GrantID,
        at moment: PolicyTime,
        newScope: ScopeID,
        startingFrom preset: PresetKey
    ) -> PolicyChange? {
        guard choices.contains(choice) else { return nil }
        let reach = first.reach
        switch choice {
        case .keepStopped, .allowOnce:
            return nil
        case .allowForSession:
            guard let root = reach.session?.root, let destination = reach.sessionGrant else { return nil }
            return (try? Grant.forSession(id: grant, root: root, destination: destination, issued: moment))
                .map(PolicyChange.grant)
        case .addToScope:
            guard let owner = reach.owner, let entry = reach.mayReach else { return nil }
            return .addition(ScopeAddition(
                owner: owner,
                project: reach.project,
                list: .mayReach,
                entry: entry,
                newScope: newScope,
                startingFrom: preset
            ))
        }
    }
}
