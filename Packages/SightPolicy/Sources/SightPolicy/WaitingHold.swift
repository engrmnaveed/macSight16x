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

    /// The flows that wait on it, at most `mostFlows`.
    private(set) var flows: [ConnectionID]

    /// How many flows joined it in all.
    private(set) var joined = 1

    /// The steady reading at which the prompt first named it, or `nil` while it is queued.
    var shown: Int64?

    init(id: HoldID, first: HeldFlow, terms: HoldTerms) {
        self.id = id
        key = HoldKey(first)
        self.first = first
        self.terms = terms
        flows = [first.flow]
    }

    /// Whether another flow can wait on it.
    var hasRoom: Bool {
        flows.count < Self.mostFlows
    }

    /// The steady reading it ends at if nobody answers.
    var deadline: Int64 {
        terms.deadline(shownAt: shown)
    }

    /// The choices the person has.
    var choices: [HoldChoice] {
        HoldChoice.offered(for: first, waiting: flows.count)
    }

    /// Adds a flow. One that waits on it already is not counted twice.
    mutating func join(_ flow: ConnectionID) {
        guard !flows.contains(flow), hasRoom else { return }
        flows.append(flow)
        joined += 1
    }

    /// Takes a flow off that the program closed. The hold still waits, so that a retry can join it.
    mutating func leave(_ flow: ConnectionID) {
        flows.removeAll { $0 == flow }
    }

    /// Whether a pause of `actor`, or of every agent and bot when `nil`, covers it. A pause of an agent covers the
    /// sessions started inside that agent's sessions too.
    func isPaused(by actor: ActorRef?) -> Bool {
        guard let actor else {
            if case .session = first.key.actor {
                return true
            }
            return false
        }
        switch (actor.kind, first.key.actor) {
        case let (.agent(agent), .session(session)):
            return ([session.root] + session.chain.sessions).contains {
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
