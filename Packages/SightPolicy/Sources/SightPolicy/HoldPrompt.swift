// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// What the one hold prompt shows (C1): the hold it asks about, what waits on it and what the person can answer.
///
/// It can name the site a browser's hold is about, for as long as the hold waits, so that the person can decide. It is
/// not `Codable`: nothing of it is stored.
public struct HoldPrompt: Sendable, Equatable {
    /// The hold it asks about. An allowing answer covers this hold's session and no other.
    public let hold: HoldID

    /// Its first flow, which stands for them all: they share its actor, its destination and the kind of reason they
    /// were held for. Its port and its amount are its own, and so are given for all of them below; so are its process
    /// and the very rule or reason that held it.
    public let first: HeldFlow

    /// How many flows wait on it.
    public let flowsWaiting: Int

    /// Every port the waiting flows reach, each once, the lowest first. At most one for each flow.
    public let ports: [UInt16]

    /// Whether a waiting flow reaches a port that is not known.
    public let hasPortNotKnown: Bool

    /// What is known of the bytes of the waiting flows, the largest among them: an answer that allows lets them all go.
    public let amounts: HoldAmounts

    /// The other holds of the same actor and destination: other sessions of the agent, flows held for another kind of
    /// reason, or flows past the most one hold takes. Keep stopped covers them too.
    public let alsoWaiting: [HoldID]

    /// The steady reading it ends at if nobody answers.
    public let deadline: Int64

    /// What its flows become then. The settings alone do not say it: a hold the person asked for that has less than
    /// its whole countdown left ends by Stop.
    public let onTimeout: PolicySettings.TimeoutVerdict

    /// The choices that would change the outcome. `HoldQueue.resolve` refuses any other.
    public let choices: [HoldChoice]

    init(_ waiting: WaitingHold, alsoWaiting: [HoldID]) {
        hold = waiting.id
        first = waiting.first
        flowsWaiting = waiting.flows.count
        ports = Set(waiting.flows.compactMap(\.port)).sorted()
        hasPortNotKnown = waiting.flows.contains { $0.port == nil }
        amounts = HoldAmounts(waiting)
        self.alsoWaiting = alsoWaiting
        deadline = waiting.deadline
        onTimeout = waiting.unanswered(at: waiting.deadline)
        choices = waiting.choices
    }

    /// Where a choice reaches, which the words on its control must name, or `nil` for one the prompt does not offer.
    ///
    /// Add to scope reaches the whole service where the host is on a domain of the service's own. Every other choice
    /// is for the one destination, whatever service it is on.
    public func reach(of choice: HoldChoice, in classes: DestinationClasses) -> AnswerTarget? {
        guard choices.contains(choice) else { return nil }
        let target = first.reach.target
        if choice == .addToScope, let service = target.service(in: classes) {
            return .service(service)
        }
        return target.answerTarget
    }

    /// The change to the policy a choice makes, or `nil` if it makes none: Keep stopped, Allow once and a choice the
    /// prompt does not offer.
    ///
    /// - Parameters:
    ///   - moment: When the person chose.
    ///   - classes: The knowledge base the policy is compiled with, which says what service a host is on.
    ///   - preset: The preset the actor starts on if it has no scope at all.
    ///   - newID: Gives an identifier that was never used, for the grant or for a scope the actor had none of.
    public func change(
        for choice: HoldChoice,
        at moment: PolicyTime,
        in classes: DestinationClasses,
        startingFrom preset: PresetKey,
        newID: () -> UUID
    ) -> PolicyChange? {
        guard choices.contains(choice) else { return nil }
        let reach = first.reach
        switch choice {
        case .keepStopped, .allowOnce:
            return nil
        case .allowForSession:
            guard let root = reach.session?.root, let destination = reach.sessionGrant else { return nil }
            let id = GrantID(rawValue: newID())
            return (try? Grant.forSession(id: id, root: root, destination: destination, issued: moment))
                .map(PolicyChange.grant)
        case .addToScope:
            guard let owner = reach.owner, let entry = reach.target.entry(in: classes) else { return nil }
            return .addition(ScopeAddition(
                owner: owner,
                project: reach.project,
                list: .mayReach,
                entry: entry,
                newScope: ScopeID(rawValue: newID()),
                startingFrom: preset
            ))
        }
    }
}
