// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// The subject a burst shows: its key's actor, session and account, with the weakest basis any record that came into
/// the burst gave, part by part, never the last record's (the lead's ruling W1).
///
/// Every record that comes into a burst names the key's actor, session and account, since a record that names another
/// moves its connection to that key's burst. What can differ between them is the basis, and how the actor is named. The
/// burst takes the lowest strength, and the weakest fact about the session's root: not running, then not known for
/// want of coverage, then not reported, then running. It takes the weakest rule, no registry entry before a path rule
/// before a signature, with the kind and name of the first record that gave that rule, so that a name and a rule always
/// come from the same record. It never grows stronger: a connection that leaves keeps what its records said.
struct BurstSubject: Sendable, Equatable {
    private var named: Subject
    private var strength: AttributionStrength
    private var root: Observed<Bool>?

    /// The subject of the record that opened the burst.
    init(_ subject: Subject) {
        named = subject
        strength = subject.basis.strength
        root = subject.basis.sessionRootRunning
    }

    /// Takes in the subject of a record that came into the burst.
    mutating func note(_ subject: Subject) {
        if Self.rank(subject.basis.rule) < Self.rank(named.basis.rule) {
            named = subject
        } else {
            named = named.sharingAppName(with: subject)
        }
        strength = min(strength, subject.basis.strength)
        if let next = subject.basis.sessionRootRunning, root.map({ Self.rank(next) < Self.rank($0) }) ?? true {
            root = next
        }
    }

    /// The subject as the burst shows it.
    var value: Subject {
        named.with(strength: strength, sessionRootRunning: root)
    }

    /// A rule's strength: no registry entry is the weakest.
    static func rank(_ rule: MatchRule?) -> Int {
        switch rule {
        case nil: 0
        case .executablePath: 1
        case .codeSignature: 2
        }
    }

    /// A root fact's strength: a root known not to be running is the weakest ground to name the agent on.
    static func rank(_ running: Observed<Bool>) -> Int {
        switch running {
        case .known(false): 0
        case .unknown(.notCovered): 1
        case .unknown(.notReported): 2
        case .known(true): 3
        }
    }
}
