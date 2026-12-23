// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// What the one hold prompt shows (C1): the hold it asks about, what waits on it and what the person can answer.
///
/// It can name the site a browser's hold is about, for as long as the hold waits, so that the person can decide. It is
/// not `Codable`: nothing of it is stored.
public struct HoldPrompt: Sendable, Equatable {
    /// The most flows that wait on the hold it asks about.
    public static let mostFlows = WaitingHold.mostFlows

    /// The hold it asks about. An allowing answer covers this hold's session and no other.
    public let hold: HoldID

    /// Its first flow, which stands for them all: they share its actor, its destination and the kind of reason they
    /// were held for. Its port and its amount are its own, and so are given for all of them below; so are its process
    /// and the very rule or reason that held it.
    public let first: HeldFlow

    /// The flows that wait on it, which everything below is said of. An Allow once names them, so that a flow which
    /// joined after the person saw the prompt does not go through with them (`HoldResolution.Answer.allowOnce`).
    public let flows: [ConnectionID]

    /// Every port the waiting flows reach, each once, the lowest first. At most one for each flow.
    public let ports: [UInt16]

    /// Whether a waiting flow reaches a port that is not known.
    public let hasPortNotKnown: Bool

    /// How many flows joined it in all, those that closed since included. Where that is more than wait, what is said of
    /// its first flow may be said of one that has gone.
    public let flowsJoined: Int

    /// What is known of the bytes of its flows, all together: an answer that allows lets go all that wait.
    public let amounts: HoldAmounts

    /// The other holds of the same actor and destination: other sessions of the agent, flows held for another kind of
    /// reason, or flows past the most one hold takes. Keep stopped covers them too.
    public let alsoWaiting: [HoldID]

    /// Every flow that waits on it and on the holds beside it. An answer carries them, so that the record can say which
    /// of the flows it ended came after the person saw the prompt (`HoldResolution.drawn`).
    public let drawn: [ConnectionID]

    /// The steady reading it ends at if nobody answers: its countdown's end, or its cap while the prompt cannot be
    /// seen.
    public let deadline: Int64

    /// What its flows become then. The settings alone do not say it: a hold the person asked for that has less than
    /// its whole countdown left ends by Stop.
    public let onTimeout: PolicySettings.TimeoutVerdict

    /// The choices it offers, as far as the hold itself tells (`HoldChoice`). `HoldQueue.resolve` refuses any other.
    public let choices: [HoldChoice]

    init(_ waiting: WaitingHold, alsoWaiting: [WaitingHold]) {
        hold = waiting.id
        first = waiting.first
        flows = waiting.flows.map(\.flow)
        ports = Set(waiting.flows.compactMap(\.port)).sorted()
        hasPortNotKnown = waiting.flows.contains { $0.port == nil }
        flowsJoined = waiting.joined
        amounts = HoldAmounts(waiting)
        self.alsoWaiting = alsoWaiting.map(\.id)
        drawn = flows + alsoWaiting.flatMap { $0.flows.map(\.flow) }
        deadline = waiting.deadline
        onTimeout = waiting.unanswered(at: waiting.deadline)
        choices = waiting.choices
    }

    /// How many flows wait on it.
    public var flowsWaiting: Int {
        flows.count
    }

    /// Who a pause given on the prompt covers, and whose scope an entry joins, or `nil` for an actor the policy cannot
    /// name: a program with no signature of its own, or macOS on an attribution that is in doubt.
    public var owner: ActorRef? {
        first.reach.owner
    }

    /// Where a choice reaches, which the words on its control must name, or `nil` for one the prompt does not offer.
    ///
    /// Add to scope reaches the whole service where the host is on a domain of the service's own. Every other choice
    /// is for the one destination, whatever service it is on.
    public func reach(of choice: HoldChoice, with compiler: PolicyCompiler) -> AnswerTarget? {
        guard choices.contains(choice) else { return nil }
        let target = first.reach.target
        if choice == .addToScope, let service = target.service(with: compiler) {
            return .service(service)
        }
        return target.answerTarget
    }

    /// The change to the policy a choice makes, or `nil` if it makes none: Keep stopped, Allow once and a choice the
    /// prompt does not offer.
    ///
    /// - Parameters:
    ///   - moment: When the person chose.
    ///   - compiler: What the policy is compiled with, which says what service a host is on.
    ///   - preset: The preset the actor starts on if it has no scope at all.
    ///   - newID: Gives an identifier that was never used, for the grant or for a scope the actor had none of.
    public func change(
        for choice: HoldChoice,
        at moment: PolicyTime,
        with compiler: PolicyCompiler,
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
            guard let owner = reach.owner, let entry = reach.target.entry(with: compiler) else { return nil }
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
