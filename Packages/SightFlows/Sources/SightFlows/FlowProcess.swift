// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// Whose account a process runs as, as the store keeps it: never the account's number (`../decisions.md` #62 a).
public enum FlowAccount: Sendable, Hashable, CaseIterable, FlowCoded {
    /// The person's own account.
    case person
    /// Another account on this Mac.
    case another

    /// 0 the person's, 1 another account's.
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

    /// Whose account it runs as.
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
            account: FlowFact(record.ownerUserID.map { FlowAccount(ownerUserID: $0, personUserID: personUserID) })
        )
    }
}

extension FlowAccount {
    /// Whose account a process with an owner runs as: the one place that says what an account's number means.
    init(ownerUserID: UInt32, personUserID: UInt32) {
        self = ownerUserID == personUserID ? .person : .another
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
