// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet

// The sampling provider holds every record it builds to its own table before sending it, so a reader that reports
// more than the provider covers cannot make a record claim it (architecture §16.4).

extension Coverage {
    /// A fact as this coverage allows it: `notCovered` where there is no coverage, and `notReported` in place of
    /// `notCovered` where there is.
    func clamped<Value>(_ fact: Observed<Value>) -> Observed<Value> {
        switch (self, fact) {
        case (.unavailable, _): .unknown(.notCovered)
        case (_, .unknown(.notCovered)): .unknown(.notReported)
        default: fact
        }
    }
}

extension ProcessCapabilities {
    /// The record as this table allows it, for the person's processes or for everyone else's.
    func honest(_ process: ObservedProcess, personUserID: UInt32) -> ObservedProcess {
        var record = process
        record.source = provider
        let table = process.ownerUserID == .known(personUserID) ? sameUser : otherAccounts
        record.parent = table.parent.clamped(record.parent)
        record.ownerUserID = table.owner.clamped(record.ownerUserID)
        record.executablePath = table.executable.clamped(record.executablePath)
        record.name = table.executable.clamped(record.name)
        record.signing = table.signingIdentity.clamped(record.signing)
        record.workingDirectory = table.workingDirectory.clamped(record.workingDirectory)
        record.responsible = table.responsibleProcess.clamped(record.responsible)
        if let exit = record.exit, exit.isExact, table.startAndExit != .exact {
            record.exit = ProcessExit(time: exit.time, isExact: false)
        }
        return record
    }
}

extension ProviderCapabilities {
    /// The record as this table allows it.
    func honest(_ connection: ObservedConnection) -> ObservedConnection {
        var record = connection
        record.source = provider
        record.process = coverage.process.clamped(record.process)
        record.remote = coverage.remoteAddress.clamped(record.remote)
        record.direction = coverage.direction.clamped(record.direction)
        record.hostName = coverage.hostName.clamped(record.hostName)
        if case let .known(name) = record.hostName, !nameSources.contains(name.source) {
            record.hostName = .unknown(.notReported)
        }
        record.bytes = coverage.bytes.clamped(record.bytes)
        if coverage.startAndEnd != .exact {
            record.firstSeenIsStart = false
            if let end = record.end, end.isExact {
                record.end = ConnectionEnd(time: end.time, isExact: false)
            }
        }
        return record
    }
}
