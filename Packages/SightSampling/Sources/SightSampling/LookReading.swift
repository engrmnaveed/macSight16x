// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What one look asks the readers for: whole or compared, what to compare with, whose sockets to read and how many.
public struct LookPlan: Sendable, Equatable {
    /// The look, as the schedule began it.
    public var start: LookStart

    /// Whether the look reads every process whole (`WholeScanRule`).
    public var isWholeScan: Bool

    /// What a comparison compares with, or `nil` for a whole scan.
    public var baseline: ProcessBaseline?

    /// The account the person's processes run as: only theirs have their sockets read.
    public var personUserID: UInt32

    /// The most socket records the look reads, of every family.
    public var socketLimit: Int

    /// Makes a plan.
    public init(
        start: LookStart,
        isWholeScan: Bool,
        baseline: ProcessBaseline?,
        personUserID: UInt32,
        socketLimit: Int
    ) {
        self.start = start
        self.isWholeScan = isWholeScan
        self.baseline = baseline
        self.personUserID = personUserID
        self.socketLimit = socketLimit
    }
}

/// What one look read through the seams, before it takes the signatures known.
public struct LookRead: Sendable, Equatable {
    /// Every process listed, or why the list could not be read.
    public var processes: Result<ProcessScan, ReadFailure>

    /// The sockets of the person's processes, as far as the look read them; a process of the person's with no entry
    /// was not read, since the look reached its cap first.
    public var sockets: [ProcessKey: SocketsReading]

    /// How many socket records of every family the look read.
    public var socketsRead: Int

    /// How many of them did not check out and were passed over.
    public var socketsUnclassified: Int

    /// Makes what a look read.
    public init(
        processes: Result<ProcessScan, ReadFailure>,
        sockets: [ProcessKey: SocketsReading],
        socketsRead: Int,
        socketsUnclassified: Int = 0
    ) {
        self.processes = processes
        self.sockets = sockets
        self.socketsRead = socketsRead
        self.socketsUnclassified = socketsUnclassified
    }
}

/// How a look reads through the seams: the process list, whole or compared, then the sockets of each of the person's
/// processes in the order listed, until the look's cap on socket records is spent. Pure: it calls only the readers it
/// is given, and runs off the provider's actor (`SamplingReadQueue`).
public enum LookReading {
    /// Reads one look.
    public static func read(
        _ plan: LookPlan,
        processes: any ProcessReader,
        sockets: any SocketReader
    ) -> LookRead {
        let scan = processes.scanProcesses(comparedWith: plan.isWholeScan ? nil : plan.baseline)
        guard case let .success(found) = scan else {
            return LookRead(processes: scan, sockets: [:], socketsRead: 0)
        }
        var read: [ProcessKey: SocketsReading] = [:]
        var left = max(0, plan.socketLimit)
        var unclassified = 0
        for reading in found.list.processes {
            guard case let .success(facts) = reading.facts, facts.ownerUserID == .known(plan.personUserID),
                  read[facts.key] == nil
            else { continue }
            // Out of sockets to read: this process and every one after it are not read, and the look is capped.
            guard left > 0 else { break }
            let result = sockets.readSockets(of: facts.key, limit: left)
            read[facts.key] = result.reading
            left -= min(left, max(0, result.socketsRead))
            unclassified += max(0, result.unclassified)
        }
        return LookRead(
            processes: scan,
            sockets: read,
            socketsRead: max(0, plan.socketLimit) - left,
            socketsUnclassified: unclassified
        )
    }
}
