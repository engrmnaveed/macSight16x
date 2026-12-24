// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// A hold that waits, as the queue keeps it.
struct WaitingHold: Sendable, Equatable {
    /// The most flows that wait on one hold (`docs/decisions.md` #50): the most "Allow once" lets through.
    static let mostFlows = 32

    /// The hold.
    let id: HoldID

    /// What binds it, from its first flow.
    let key: HoldKey

    /// Its first flow.
    let first: HeldFlow

    /// How long it waits and what it becomes.
    let terms: HoldTerms

    /// The flows that wait on it, at most `mostFlows`, in the order they joined it.
    private(set) var flows: [HeldFlow]

    /// How many flows joined it in all, but for those an answer left out (`keep(only:)`).
    private(set) var joined = 1

    /// What had already left on all the flows that joined it when each was held, those that closed since included.
    private(set) var alreadySent: UInt64

    /// The steady reading from which on the prompt has named it in sight of the person, or `nil` while it is queued or
    /// the prompt cannot be seen.
    var shown: Int64?

    init(id: HoldID, first: HeldFlow, terms: HoldTerms) {
        self.id = id
        key = HoldKey(first)
        self.first = first
        self.terms = terms
        flows = [first]
        alreadySent = first.amount.alreadySent
    }

    /// Whether another flow can wait on it.
    var hasRoom: Bool {
        flows.count < Self.mostFlows
    }

    /// The steady reading it ends at if nobody answers.
    var deadline: Int64 {
        terms.deadline(shownAt: shown)
    }

    /// Whether the person had been asked about it by a steady reading: the prompt had named it, in sight, for its whole
    /// countdown. A moment on the prompt at the end of its cap, or until the app went away, is not asking.
    func wasAsked(by steady: Int64) -> Bool {
        terms.isCountdownOver(shownAt: shown, by: steady)
    }

    /// What its flows become if it ends at a steady reading with no answer.
    func unanswered(at steady: Int64) -> PolicySettings.TimeoutVerdict {
        terms.unanswered(wasAsked: wasAsked(by: steady))
    }

    /// The choices the person has.
    var choices: [HoldChoice] {
        HoldChoice.offered(for: first, waiting: flows.count)
    }

    /// What Keep stopped can cover its flows under, each once: those that wait on it and its first, which the program
    /// may have closed.
    var retryKeys: [RetryKey] {
        ([first] + flows).flatMap(RetryKey.all).eachOnce()
    }

    /// Whether Keep stopped, answered to a prompt that named `named`, covers it: the two share the prompt, or it is the
    /// same actor's and every flow of it has one of `targets`, those of the holds that share it.
    func isKeptStopped(with named: HoldKey, at targets: Set<HoldTarget>) -> Bool {
        key.sharesPrompt(with: named) || key.retry.subject.isSameActor(as: named.retry.subject)
            && ([first] + flows).allSatisfy { !targets.isDisjoint(with: RetryKey.all($0).map(\.target)) }
    }

    /// Whether each of its flows, and its first, would be stopped by what is kept stopped if it were tried again.
    func isKeptStopped(by kept: KeptStops, at steady: Int64) -> Bool {
        ([first] + flows).allSatisfy { kept.hold(for: $0, at: steady) != nil }
    }

    /// Whether a flow waits on it.
    func holds(_ flow: ConnectionID) -> Bool {
        flows.contains { $0.flow == flow }
    }

    /// Adds a flow. One that waits on it already is not counted twice.
    mutating func join(_ held: HeldFlow) {
        guard !holds(held.flow), hasRoom else { return }
        flows.append(held)
        joined += 1
        alreadySent = HoldAmounts.sum(alreadySent, held.amount.alreadySent)
    }

    /// Takes a flow off that the program closed. The hold still waits, so that a retry can join it.
    mutating func leave(_ flow: ConnectionID) {
        flows.removeAll { $0.flow == flow }
    }

    /// Keeps the flows an answer is for, and gives back the others, which it does not count any more.
    mutating func keep(only answered: Set<ConnectionID>) -> [HeldFlow] {
        let others = flows.filter { !answered.contains($0.flow) }
        flows.removeAll { !answered.contains($0.flow) }
        joined -= others.count
        return others
    }

    /// Whether an answer that lasts, given to the hold `named`, lets this one's flows through too: the same subject
    /// and target, and a choice that is offered here as well. An entry also has to be in the scope these flows are
    /// judged by.
    func isCovered(by choice: HoldChoice, to named: WaitingHold) -> Bool {
        guard key.retry.subject == named.key.retry.subject, key.retry.target == named.key.retry.target,
              choices.contains(choice)
        else { return false }
        return choice != .addToScope || first.reach.sharesEntry(with: named.first.reach)
    }

    /// Whether a pause of `actor`, or of every agent and bot when `nil`, covers it. A pause of an agent covers the
    /// sessions started inside that agent's sessions too, and one whose enclosing sessions are not all known, since
    /// it may be one of those.
    func isPaused(by actor: ActorRef?) -> Bool {
        guard let actor else {
            if case .session = first.key.actor {
                return true
            }
            return false
        }
        switch (actor.kind, first.key.actor) {
        case let (.agent(agent), .session(session)):
            return !session.chain.isComplete || session.chain.leftOut > 0
                || ([session.root] + session.chain.sessions).contains {
                    PolicyText.same($0.agent.rawValue, agent.rawValue)
                }
        case let (.app(paused), .app(signature)), let (.app(paused), .possibleAgent(signature)):
            return signature == paused
        case (.system, .system):
            return true
        default:
            return false
        }
    }
}
