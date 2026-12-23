// SPDX-License-Identifier: Apache-2.0

import SightExplain
import SightPolicy

/// What the policy did with a run of sample connections, stated as data: demo mode runs no policy engine, and the copy
/// guide (§8) and the Activity frames (B4) say what each sample connection got.
enum SamplePolicy: Sendable, Equatable {
    /// Passed: in its actor's scope for an agent or a bot (B4 shows Claude Code's, Cursor's and OpenClaw's rows "In
    /// scope", and B8 says Claude Code's other services are in scope), and with no scope for an app or macOS.
    case passed

    /// Noted as new: outside its agent's scope, and new for the agent and for this Mac, which its score makes a note
    /// (the guide's 09:26 row, "New: noted, waiting in review" in B4).
    case notedAsNew

    /// Held while it waited for the person, and kept stopped by them when it ended (the guide's 09:40 row and "The
    /// hold, in full"). `attempted` is what it tried to send, in bytes.
    case heldThenKeptStopped(attempted: UInt64)

    /// Another account's, which is only shown: it passes before any scope is asked (`docs/decisions.md` #62 a).
    case shownOnly

    /// Whether the connection reached its destination.
    var letsThrough: Bool {
        switch self {
        case .passed, .notedAsNew, .shownOnly: true
        case .heldThenKeptStopped: false
        }
    }

    /// What the policy decided about a connection of this run as it started, and why, made by an actor that has a scope
    /// or not.
    func decision(hasScope: Bool) -> (verdict: Verdict, reason: ReasonCode) {
        switch self {
        case .passed: (.pass, hasScope ? .inScope : .noScope)
        case .notedAsNew: (.note, .scored)
        case .heldThenKeptStopped: (.hold, .scored)
        case .shownOnly: (.pass, .otherAccount)
        }
    }

    /// The verdict and its reason as the connection's record has them, while its hold waits or once the connection
    /// ended: the decision, or a stop where the person kept a held connection stopped.
    func verdict(hasScope: Bool, ended: Bool) -> (verdict: Verdict, reason: ReasonCode) {
        let decided = decision(hasScope: hasScope)
        return (ended && !letsThrough ? .stop : decided.verdict, decided.reason)
    }

    /// What was noticed about a connection of this run where the score decided it, with policy-engine §4's points, and
    /// nothing otherwise. Each of the two is an agent's, and new for this Mac.
    ///
    /// The hold's are the copy guide's three (§8) and that the place is new for the agent, where the evaluator would
    /// give two more (`docs/engineering/architecture.md` §15.1 (c)). The prompt has room for three, and its Where row
    /// says already that the place is new for this Mac, so the agent's own first contact stands there and the guide's
    /// third is in the details. `lastRead` is the last thing a person keeps secret that the session read before the
    /// connection, and how long before.
    func signals(lastRead: (thing: SensitiveThing, before: Duration)?) throws(DecisionRefusal) -> [DecisionSignal] {
        switch self {
        case .passed, .shownOnly:
            return []
        case .notedAsNew:
            return try [
                DecisionSignal(.autonomousActor(.agent), points: 2),
                DecisionSignal(.newForActor(historyComplete: true), points: 2),
                DecisionSignal(.newForMac(historyComplete: true), points: 1),
            ]
        case let .heldThenKeptStopped(attempted):
            var signals = try [
                DecisionSignal(.upload(attempted, .moreThanKnownUsual, .new), points: 3),
                DecisionSignal(.newForActor(historyComplete: true), points: 2),
                DecisionSignal(.newForMac(historyComplete: true), points: 1),
            ]
            if let lastRead {
                try signals.append(DecisionSignal(
                    .sensitiveRead(lastRead.thing, before: lastRead.before),
                    points: 4
                ))
            }
            return signals
        }
    }
}

/// What the sample tables state about one connection beyond its record: its place among the day's connections, what
/// the policy did with it, whether it was a first contact, and whether the timeline reads it as sampled.
struct ConnectionOrigin: Sendable, Equatable {
    /// Its position in the day's connections, which its identifiers are made from.
    let index: Int

    /// What the policy did with its run.
    let policy: SamplePolicy

    /// Whether it was the first time Sight saw its actor, or any actor on the Mac, contact its destination.
    let isFirstContact: Bool

    /// Whether the timeline reads it as the sampling provider sees it: no byte counts, and first and last sightings
    /// rather than a start and an end (the lead's ruling D4 on M2-11, for OpenClaw's 03:10 check). Its record carries
    /// no bytes, so the day's totals are the same read either way.
    var isSampled = false
}
