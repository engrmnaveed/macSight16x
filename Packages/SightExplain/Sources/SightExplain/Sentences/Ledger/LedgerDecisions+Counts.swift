// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What the sentences beside the destinations list count of what was decided, for places whose rows are not on screen.
///
/// Each follows the words a row's status is made of (`VerdictWord.init(_:)`), so that whatever makes a row read Held,
/// Stopped or Noted is counted by one of them. One connection can be in two: one stopped since its hold is in both.
extension LedgerDecisions {
    /// How many connections a scope, a rule or the person stopped: by the latest record of each, or by a hold that
    /// ended with a stop.
    var stopped: Int {
        holds.reduce(withoutHold.stopped) { sum, hold in
            hold.isStop ? sum + hold.decisions.connections : sum + hold.decisions.stopped
        }
    }

    /// How many connections are held: they wait for the person's answer, or their latest record says they are held.
    var held: Int {
        holds.reduce(withoutHold.held) { $0 + $1.held }
    }

    /// How many connections were held and ended with no answer known.
    var heldAnswerNotKnown: Int {
        holds.reduce(0) { $0 + $1.heldAnswerNotKnown }
    }
}

private extension LedgerHold {
    /// Whether the hold ended with its connections stopped.
    var isStop: Bool {
        switch outcome {
        case .keptStoppedByYou, .stoppedAtTimeout: true
        case .waiting, .allowedOnce, .allowedForSession, .addedToScope: false
        }
    }

    /// The connections that were held last: every one of a hold that waits, and of one the person let through those
    /// whose latest record says that they are held again.
    var heldLast: Int {
        if isStop {
            0
        } else if outcome == .waiting {
            decisions.connections
        } else {
            decisions.held
        }
    }

    var held: Int {
        min(openConnections, heldLast)
    }

    var heldAnswerNotKnown: Int {
        heldLast - held
    }
}
