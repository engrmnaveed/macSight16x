// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What a process provider can and cannot tell, as data.
///
/// Two tables, because a provider can know less about other accounts' processes than about the person's own.
public struct ProcessCapabilities: Sendable, Codable, Equatable {
    /// The provider this describes.
    public var provider: ProcessProviderID

    /// What it knows about processes of the logged-in account.
    public var sameUser: ProcessCoverage

    /// What it knows about processes of root, system accounts and other people.
    public var otherAccounts: ProcessCoverage

    /// The time between two looks, or `nil` when the system tells it about every process as it happens. A provider
    /// with an interval keeps the stream contract's rules for a look (`ProcessProvider`).
    public var interval: Duration?

    /// How many running processes it holds beyond `ProviderStream.openRecordLimit`, which no stream reports, running
    /// or exited. Once a stream reports the limit's worth, a new process waits until one of those exits.
    ///
    /// Counted at each look, or as it changes for a provider that does not look at intervals. Not known until it
    /// has counted (`notReported`).
    public var processesOverLimit: Observed<UInt32>

    /// Makes a report. Every field is asked for: a capability is never assumed.
    public init(
        provider: ProcessProviderID,
        sameUser: ProcessCoverage,
        otherAccounts: ProcessCoverage,
        interval: Duration?,
        processesOverLimit: Observed<UInt32>
    ) {
        self.provider = provider
        self.sameUser = sameUser
        self.otherAccounts = otherAccounts
        self.interval = interval
        self.processesOverLimit = processesOverLimit
    }

    /// How well this provider knows one kind of fact, for the person's own processes or for everyone else's.
    public func coverage(of fact: ProcessFact, ownedByPerson: Bool) -> Coverage {
        (ownedByPerson ? sameUser : otherAccounts)[fact]
    }
}

public extension ProcessCapabilities {
    /// The facts where a record claims more, or something other, than this table allows.
    ///
    /// Pass the capabilities of the provider that made the record, and whether the process belongs to the
    /// logged-in account. A record contradicts the table when it has a value for a fact the provider cannot
    /// know, when it gives the wrong reason for not having one, or when it calls an exit exact and the
    /// provider is not. Empty means the record is as honest as the table.
    func contradictions(in process: ObservedProcess, ownedByPerson: Bool) -> Set<ProcessFact> {
        let table = ownedByPerson ? sameUser : otherAccounts
        var found: Set<ProcessFact> = []
        if !table.parent.allows(process.parent) {
            found.insert(.parent)
        }
        if !table.owner.allows(process.ownerUserID) {
            found.insert(.owner)
        }
        if !table.executable.allows(process.executablePath) || !table.executable.allows(process.name) {
            found.insert(.executable)
        }
        if !table.signingIdentity.allows(process.signing) {
            found.insert(.signingIdentity)
        }
        if !table.workingDirectory.allows(process.workingDirectory) {
            found.insert(.workingDirectory)
        }
        if !table.responsibleProcess.allows(process.responsible) {
            found.insert(.responsibleProcess)
        }
        if process.exit?.isExact == true, table.startAndExit != .exact {
            found.insert(.startAndExit)
        }
        return found
    }
}
