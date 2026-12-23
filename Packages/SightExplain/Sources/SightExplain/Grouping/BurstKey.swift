// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet
import SightPolicy

/// What two connections share to be in one burst: the subject, the destination and the class of line, each made of
/// identifiers alone.
///
/// No display name and no `SentenceName` is part of it, and neither is a claimed name: two actors can share a name,
/// and a program can claim any name it likes (policy-engine §3.1).
struct BurstKey: Hashable, Sendable {
    /// The subject: its session if it has one, with its actor, and whose account its program runs as, so that one
    /// actor's connections under two accounts are never one burst (`../decisions.md` #62 a).
    struct Subject: Hashable {
        let actor: ActorID
        let session: SessionID?
        let account: SightExplain.Subject.Account
    }

    /// The destination: a service's key, a bound host's bytes, an address with the reason it has no name, a port of
    /// this Mac, or not kept. An IPv4-mapped IPv6 address is the IPv4 address it carries, as the policy reads it. All
    /// that is not kept is one key, since nothing says whether it was one place or several.
    enum Destination: Hashable {
        case service(ServiceKey)
        case host(HostName)
        case address(InternetAddress, UnknownReason)
        case thisMac(Observed<UInt16>)
        case notKept
    }

    /// The class of line: flowing, one hold, or stopped for one reason.
    enum Line: Hashable {
        case flowing
        case held(HoldID)
        case stopped(ReasonCode?)
    }

    /// The three classes, which the limit on open bursts for a subject counts by.
    enum Kind: Hashable {
        case flowing
        case held
        case stopped
    }

    /// A subject and a class, which the limit on open bursts for a subject counts by.
    struct Group: Hashable {
        let subject: Subject
        let kind: Kind
    }

    let subject: Subject
    let destination: Destination
    let line: Line

    var group: Group {
        Group(subject: subject, kind: line.kind)
    }
}

extension BurstKey {
    /// The key of a connection's first record.
    init(_ record: ConnectionActivity) {
        self.init(
            subject: Subject(record.subject),
            destination: Destination(record.destination.naming),
            line: Line(record)
        )
    }

    /// The key a later record of a connection in a burst of this key gives the connection: the subject and destination
    /// the record names, and its line if that is stricter than this key's (`Line.movesTo(_:)`), else this key's line.
    /// A connection whose key this changes moves to the burst of the new key (the lead's ruling W1). One that a record
    /// says is another account's keeps no line from before: it flows, as all of that account's do.
    func following(_ record: ConnectionActivity) -> BurstKey {
        let next = Line(record)
        return BurstKey(
            subject: Subject(record.subject),
            destination: Destination(record.destination.naming),
            line: line.movesTo(next) || !record.isDecidedForPerson ? next : line
        )
    }
}

extension BurstKey.Subject {
    /// The part of the key a subject gives: its actor, its session and its account. Never its name or its basis.
    init(_ subject: SightExplain.Subject) {
        self.init(actor: subject.id, session: subject.session, account: subject.account)
    }
}

extension BurstKey.Destination {
    init(_ naming: SightExplain.Destination.Naming) {
        switch naming {
        case let .service(key, _, _):
            self = .service(key)
        case let .host(bound):
            self = .host(bound.host)
        case let .address(address, reason):
            self = .address(address.ipv4MappedAsIPv4, reason)
        case let .thisMac(_, port):
            self = .thisMac(port)
        case .notKept:
            self = .notKept
        }
    }
}

extension BurstKey.Line {
    /// A record's class: held when it has a hold, whatever its verdict now; stopped when its verdict is stop with no
    /// hold; flowing otherwise, and always for another account's connection (`ConnectionActivity.isDecidedForPerson`).
    init(_ record: ConnectionActivity) {
        guard record.isDecidedForPerson else {
            self = .flowing
            return
        }
        if let hold = record.hold {
            self = .held(hold.id)
        } else if record.verdict == .stop {
            self = .stopped(record.reason)
        } else {
            self = .flowing
        }
    }

    var kind: BurstKey.Kind {
        switch self {
        case .flowing: .flowing
        case .held: .held
        case .stopped: .stopped
        }
    }

    /// Whether an open connection in a line of this class moves when a record gives it `next`: a flowing connection
    /// that is held or stopped, and a connection that comes into a new hold. A held or stopped line never gives a
    /// connection back to a flowing one, a stopped line keeps a connection stopped again for another reason, and a held
    /// line keeps its connection when the hold ends, whatever its later records say.
    func movesTo(_ next: BurstKey.Line) -> Bool {
        switch (self, next) {
        case (.flowing, .held), (.flowing, .stopped), (.stopped, .held):
            true
        case let (.held(current), .held(other)):
            current != other
        default:
            false
        }
    }
}
