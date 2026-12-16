// SPDX-License-Identifier: Apache-2.0

import SightPolicy

/// What the policy did with a run of sample connections, stated as data: demo mode runs no policy engine, and the copy
/// guide (§8) and the Activity frames (B4) say what each sample connection got.
enum SamplePolicy: Sendable, Equatable {
    /// Passed: in its actor's scope for an agent or a bot (B4 shows Claude Code's, Cursor's and OpenClaw's rows "In
    /// scope", and B8 says Claude Code's other services are in scope), and with no scope for an app or macOS.
    case passed

    /// Noted as new: the destination is in scope only as "anywhere", and new for the actor (the guide's 09:26 row,
    /// "New: noted, waiting in review" in B4).
    case notedAsNew

    /// Held while it waited for the person, and kept stopped by them when it ended (the guide's 09:40 row and "The
    /// hold, in full"). `attempted` is what it tried to send, in bytes.
    case heldThenKeptStopped(attempted: UInt64)

    /// The verdict and its reason for a connection of this run, made by an actor that has a scope or not, while its
    /// hold waits or once the connection ended.
    func verdict(hasScope: Bool, ended: Bool) -> (verdict: Verdict, reason: ReasonCode) {
        switch self {
        case .passed: (.pass, hasScope ? .inScope : .noScope)
        case .notedAsNew: (.note, .inScopeNew)
        case .heldThenKeptStopped: (ended ? .stop : .hold, .scored)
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
