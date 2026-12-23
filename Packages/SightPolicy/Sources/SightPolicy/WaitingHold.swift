// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// A hold that waits, as the queue keeps it.
struct WaitingHold: Sendable, Equatable {
    /// The most flows that wait on one hold (`docs/decisions.md` #50): the most "Allow once" lets through.
    static let mostFlows = 32

    /// A flow that waits, with what the prompt says of it.
    struct Flow: Equatable {
        /// The flow.
        let id: ConnectionID
        /// The port it reaches, or `nil` if that is not known.
        let port: UInt16?
        /// What is known of its bytes.
        let amount: HoldAmount

        init(_ held: HeldFlow) {
            id = held.flow
            port = held.port
            amount = held.amount
        }
    }

    /// The hold.
    let id: HoldID

    /// What binds it, from its first flow.
    let key: HoldKey

    /// Its first flow.
    let first: HeldFlow

    /// How long it waits and what it becomes.
    let terms: HoldTerms

    /// The flows that wait on it, at most `mostFlows`.
    private(set) var flows: [Flow]

    /// How many flows joined it in all.
    private(set) var joined = 1

    /// Whether every flow that joined it was held before any of its data left, those that closed since included.
    private(set) var isBeforeAnyData: Bool

    /// The steady reading at which the prompt first named it, or `nil` while it is queued.
    var shown: Int64?

    init(id: HoldID, first: HeldFlow, terms: HoldTerms) {
        self.id = id
        key = HoldKey(first)
        self.first = first
        self.terms = terms
        flows = [Flow(first)]
        isBeforeAnyData = first.amount.isBeforeAnyData
    }

    /// Whether another flow can wait on it.
    var hasRoom: Bool {
        flows.count < Self.mostFlows
    }

    /// The steady reading it ends at if nobody answers.
    var deadline: Int64 {
        terms.deadline(shownAt: shown)
    }

    /// Whether the person had been asked about it by a steady reading: the prompt had named it for its whole countdown.
    /// A moment on the prompt at the end of its cap, or until the app went away, is not asking.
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

    /// Whether a flow waits on it.
    func holds(_ flow: ConnectionID) -> Bool {
        flows.contains { $0.id == flow }
    }

    /// Adds a flow. One that waits on it already is not counted twice.
    mutating func join(_ held: HeldFlow) {
        guard !holds(held.flow), hasRoom else { return }
        flows.append(Flow(held))
        joined += 1
        isBeforeAnyData = isBeforeAnyData && held.amount.isBeforeAnyData
    }

    /// Takes a flow off that the program closed. The hold still waits, so that a retry can join it.
    mutating func leave(_ flow: ConnectionID) {
        flows.removeAll { $0.id == flow }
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
