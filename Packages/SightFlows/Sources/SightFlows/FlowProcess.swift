// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// Whose account a process belongs to, as the store keeps it: never the account's number (`../decisions.md` #62 a).
///
/// Root and the accounts that macOS runs its services under are nobody's login, so of a process that runs as one of
/// them the account is not known.
public enum FlowAccount: Sendable, Hashable, CaseIterable, FlowCoded {
    /// The person's own account.
    case person
    /// Another person's login on this Mac (`AccountKind.anotherLogin`), told by the user ID the process runs as while
    /// no provider says whose login it belongs to. Until then a program the person started as that account is here too.
    case another

    /// 0 the person's, 1 another login's.
    public var code: Int64 {
        switch self {
        case .person: 0
        case .another: 1
        }
    }
}

/// A process a stored connection names, as the store keeps it: only what a reader needs to say who made the
/// connection. Never its arguments, its environment, its working directory or its account's number (security-privacy
/// §4). Paths, names and signing identifiers are observed text.
public struct FlowProcess: Sendable, Hashable {
    /// The process.
    public let key: ProcessKey

    /// Its program's path.
    public let path: FlowFact<ObservedString>

    /// Its short name.
    public let name: FlowFact<ObservedString>

    /// Who signed its program.
    public let signing: FlowFact<SigningIdentity>

    /// The process that started it, as first reported.
    public let parent: FlowFact<ProcessKey>

    /// Whose account it belongs to.
    public let account: FlowFact<FlowAccount>

    /// Makes a process's stored facts, or refuses a process or a parent with a pid below zero.
    public init(
        key: ProcessKey,
        path: FlowFact<ObservedString>,
        name: FlowFact<ObservedString>,
        signing: FlowFact<SigningIdentity>,
        parent: FlowFact<ProcessKey>,
        account: FlowFact<FlowAccount>
    ) throws(FlowValueRefusal) {
        try FlowPID.check(key, parent.value)
        self.key = key
        self.path = path
        self.name = name
        self.signing = signing
        self.parent = parent
        self.account = account
    }

    /// The stored facts of a provider's record: the account told from `personUserID`, the person's own account, and
    /// the working directory, the responsible process and the account's number left out.
    public init(_ record: ObservedProcess, personUserID: UInt32) throws(FlowValueRefusal) {
        try self.init(
            key: record.key,
            path: FlowFact(record.executablePath),
            name: FlowFact(record.name),
            signing: FlowFact(record.signing),
            parent: FlowFact(record.parent),
            account: .told(by: record.ownerUserID, personUserID: personUserID)
        )
    }
}

extension FlowFact<FlowAccount> {
    /// Whose account a process with an owner belongs to: the one place that says what an account's number means to the
    /// store.
    ///
    /// No provider says yet whose login a process belongs to. Of one that runs as root or under a service account that
    /// is then not known: it may be macOS's, the person's by `sudo`, or another person's.
    static func told(by owner: Observed<UInt32>, personUserID: UInt32) -> FlowFact<FlowAccount> {
        switch AccountKind(userID: owner, login: .unknown(.notCovered), personUserID: personUserID) {
        case .person: .known(.person)
        case .anotherLogin: .known(.another)
        case .system: .unknown(.notCovered)
        case .notKnown: .unknown(UnknownCode(owner.unknownReason ?? .notReported))
        }
    }
}

/// The rule every stored process identifier keeps.
enum FlowPID {
    /// Refuses a process with a pid below zero. A `nil` is no process, and passes.
    static func check(_ keys: ProcessKey?...) throws(FlowValueRefusal) {
        guard keys.allSatisfy({ ($0?.pid ?? 0) >= 0 }) else { throw .negativeProcessID }
    }
}

extension FlowProcess: RedactedPrinting {
    /// A fixed placeholder. The path, name and signing identifiers are never printed.
    public static let placeholder = "<process>"
}
