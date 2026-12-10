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

    /// How many running processes wait over the limit, not reported. Not known until it has counted (`notReported`).
    ///
    /// Over the limit, a record waits. While a stream holds `ProviderStream.openRecordLimit` open records, a record
    /// that would be new is not reported. It is reported later, as `appeared`, if it is still open when one that was
    /// reported has ended: for a provider that looks at intervals, at the look after the one that reports the end,
    /// since a look admits only into the room left after the look before it; at once for one with exact times; oldest
    /// first by first sighting; stamped with the moment it is admitted, which is its `lastSeen`. A record that
    /// ended while it waited is never reported, open or ended. The count over the limit is how many are open and not
    /// reported at the latest look (now, for a provider with exact times): a present figure, not a running total.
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
