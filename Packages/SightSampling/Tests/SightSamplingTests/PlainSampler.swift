// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
import SightSampling

/// The pass's rules written plainly, to compare with: lists searched one by one, nothing indexed, no order of events
/// (the audits check the order). Connection identifiers are left out: records are compared without them.
struct PlainSampler {
    struct Open: Hashable {
        var process: ProcessKey
        var socket: SocketIdentity
    }

    /// What a plain look expects: the events of each stream as unordered lists, and the counts.
    struct Expected {
        var processEvents: [ProcessEvent] = []
        var connectionEvents: [ConnectionEvent] = []
        var counts: LookCounts?
        var isCompleted = false
    }

    let limit: Int
    let person: UInt32
    var running: [ProcessKey: ObservedProcess] = [:]
    var waiting: [ProcessKey: ObservedProcess] = [:]
    /// The last reading of each process that gave a path, while nothing since said it runs another program.
    var withPath: [ProcessKey: ProcessFacts] = [:]
    var open: [Open: ObservedConnection] = [:]
    var waitingConnections: [Open: WaitingConnection] = [:]
    /// For each open connection's socket, the processes that may still hold it: seen holding it, and not read since.
    var mayHold: [SocketIdentity: Set<ProcessKey>] = [:]
    /// How many times a look kept a connection because a process known to hold it could not be read.
    var keptForUnreadHolder = 0
    /// The hard cases of whether a connection is sighted that the plain rules met.
    var cases: Set<String> = []
    var last: Date?
    var processCauses: SpanCauses = []
    var connectionCauses: SpanCauses = []
    /// Keys reported as exited that the latest look read alive again.
    var readAfterExit: Set<ProcessKey> = []

    init(limit: Int, person: UInt32) {
        self.limit = limit
        self.person = person
    }

    /// One look. `table` is the provider's process table before the look: only for the parent links of processes the
    /// plain state does not hold, when it puts processes that wait in order.
    mutating func look(at moment: Date, causes: SpanCauses, found: LookFindings, table: ProcessTableState) -> Expected {
        var expected = Expected()
        if let last, moment <= last {
            processCauses.formUnion(causes)
            connectionCauses.formUnion(causes)
            return expected
        }
        guard case let .success(list) = found.processes else {
            processCauses.formUnion(causes.union(.sourceFailed))
            connectionCauses.formUnion(causes.union(.sourceFailed))
            return expected
        }
        expected.isCompleted = true
        if let gap = Self.gap(from: last, to: moment, causes: processCauses.union(causes)) {
            expected.processEvents.append(.gap(gap))
        }
        if let gap = Self.gap(from: last, to: moment, causes: connectionCauses.union(causes)) {
            expected.connectionEvents.append(.gap(gap))
        }
        let readAlive = noteReadAfterExit(list, table: table)
        expected.processEvents += processes(list, signing: found.signing, at: moment, table: table)
        let (events, read) = connections(list, sockets: found.sockets, at: moment, table: table)
        let (unreadable, hitCap) = (read.unreadable, read.hitCap)
        expected.connectionEvents += events
        let unidentified = Self.firstReadings(list).count {
            if case let .failure(failure) = $0.facts {
                return failure != .gone
            }
            if case let .success(facts) = $0.facts {
                return facts.key.pid != $0.pid
            }
            return false
        }
        expected.counts = LookCounts(
            unreadableProcesses: unreadable,
            unidentifiedProcesses: UInt32(unidentified),
            processesReadAfterExit: UInt32(readAlive.count),
            connectionsOverLimit: UInt32(waitingConnections.count),
            processesOverLimit: UInt32(waiting.count),
            processListHitCap: !list.isComplete,
            socketsHitCap: hitCap
        )
        last = moment
        // Only a list of processes that was cut costs a gap, on both streams.
        processCauses = list.isComplete ? [] : .hitCap
        connectionCauses = list.isComplete ? [] : .hitCap
        return expected
    }

    // MARK: - Processes

    func clamp(_ process: ObservedProcess) -> ObservedProcess {
        var record = process
        let ownedByPerson = process.ownerUserID == .known(person)
        if !ownedByPerson {
            record.workingDirectory = .unknown(.notCovered)
        } else if record.workingDirectory == .unknown(.notCovered) {
            record.workingDirectory = .unknown(.notReported)
        }
        record.responsible = .unknown(.notCovered)
        return record
    }

    mutating func reread(
        _ record: ObservedProcess,
        _ facts: ProcessFacts,
        _ signing: [ProcessKey: SignatureReading],
        _ moment: Date
    ) -> ObservedProcess {
        let path = path(facts)
        var again = record
        again.ownerUserID = facts.ownerUserID
        again.executablePath = path
        again.name = facts.name
        again.workingDirectory = facts.workingDirectory
        again.signing = Self.signature(signing[facts.key], path: path)
        again.lastSeen = moment
        return clamp(again)
    }

    /// The path to report for what a look read: the one it gives, or else the one of the last reading that gave any,
    /// if every reading since, this one too, had the same short name and the same identifier.
    private mutating func path(_ facts: ProcessFacts) -> Observed<ObservedString> {
        guard !facts.executablePath.isKnown, let last = withPath[facts.key] else { return facts.executablePath }
        if last.name == facts.name, last.programIdentifier.isKnown, facts.programIdentifier.isKnown {
            if last.programIdentifier == facts.programIdentifier {
                cases.insert("a path kept that a look was not given")
                return last.executablePath
            }
            cases.insert("a path not kept for another program of the same short name")
        }
        withPath[facts.key] = nil
        return facts.executablePath
    }

    mutating func processes(
        _ list: ProcessList,
        signing: [ProcessKey: SignatureReading],
        at moment: Date,
        table: ProcessTableState
    ) -> [ProcessEvent] {
        let room = max(0, limit - running.count)
        var events: [ProcessEvent] = []
        var stillRunning: [ProcessKey: ObservedProcess] = [:]
        for (key, record) in running {
            switch Self.status(of: key, in: list) {
            case let .read(facts):
                let again = reread(record, facts, signing, moment)
                var same = record
                same.lastSeen = again.lastSeen
                if same != again {
                    events.append(.changed(again))
                }
                stillRunning[key] = again
            case .gone:
                var final = record
                final.exit = ProcessExit(time: moment, isExact: false)
                events.append(.exited(final))
            case .unread:
                stillRunning[key] = record
            }
        }
        var (candidates, stillWaiting) = waitingStill(list, signing: signing, at: moment)
        candidates += firstSightings(list, signing: signing, at: moment, table: table)
        let everyone = Array(running.values) + candidates + Array(stillWaiting.values)
        candidates.sort { lhs, rhs in
            if lhs.firstSeen != rhs.firstSeen {
                return lhs.firstSeen < rhs.firstSeen
            }
            let (left, right) = (Self.depth(lhs.key, everyone, table), Self.depth(rhs.key, everyone, table))
            if left != right {
                return left < right
            }
            return (lhs.key.pid, lhs.key.startMicroseconds) < (rhs.key.pid, rhs.key.startMicroseconds)
        }
        for (index, candidate) in candidates.enumerated() {
            if index < room {
                var record = candidate
                record.lastSeen = moment
                stillRunning[record.key] = record
                events.append(.appeared(record))
            } else {
                stillWaiting[candidate.key] = candidate
            }
        }
        running = stillRunning
        waiting = stillWaiting
        notePaths(list)
        return events
    }

    /// Notes each reading that gave a path, for the processes held after the look. One that waited and was read gone is
    /// forgotten, though it lives on and is seen for the first time again.
    private mutating func notePaths(_ list: ProcessList) {
        for case let .success(facts) in Self.firstReadings(list).map(\.facts) where facts.executablePath.isKnown {
            withPath[facts.key] = facts
        }
        withPath = withPath.filter { running[$0.key] != nil || waiting[$0.key] != nil }
    }

    /// The waiting processes still there, as candidates, and those the look could not read, still waiting.
    mutating func waitingStill(
        _ list: ProcessList,
        signing: [ProcessKey: SignatureReading],
        at moment: Date
    ) -> ([ObservedProcess], [ProcessKey: ObservedProcess]) {
        var candidates: [ObservedProcess] = []
        var stillWaiting: [ProcessKey: ObservedProcess] = [:]
        for (key, record) in waiting {
            switch Self.status(of: key, in: list) {
            case let .read(facts): candidates.append(reread(record, facts, signing, moment))
            case .gone: break
            case .unread: stillWaiting[key] = record
            }
        }
        return (candidates, stillWaiting)
    }

    /// The processes the look identified for the first time.
    func firstSightings(
        _ list: ProcessList,
        signing: [ProcessKey: SignatureReading],
        at moment: Date,
        table _: ProcessTableState
    ) -> [ObservedProcess] {
        Self.firstReadings(list).compactMap { reading in
            guard case let .success(facts) = reading.facts, facts.key.pid == reading.pid,
                  running[facts.key] == nil, waiting[facts.key] == nil, !readAfterExit.contains(facts.key)
            else { return nil }
            return clamp(ObservedProcess(
                key: facts.key,
                source: .sampling,
                parent: facts.parent,
                ownerUserID: facts.ownerUserID,
                executablePath: facts.executablePath,
                name: facts.name,
                signing: Self.signature(signing[facts.key], path: facts.executablePath),
                workingDirectory: facts.workingDirectory,
                responsible: .unknown(.notCovered),
                firstSeen: moment,
                lastSeen: moment,
                exit: nil
            ))
        }
    }

    /// How many ancestors a process has on its chain, through these records and then the table.
    static func depth(_ key: ProcessKey, _ everyone: [ObservedProcess], _ table: ProcessTableState) -> Int {
        var count = 0
        var current = key
        var visited: Set<ProcessKey> = []
        while visited.insert(current).inserted {
            let record = everyone.first { $0.key == current } ?? table.process(current)
            guard case let .known(parent)? = record?.parent, parent != current else { break }
            count += 1
            current = parent
        }
        return count
    }
}

extension PlainSampler {
    /// A signature counts only for the path it was read for.
    static func signature(_ reading: SignatureReading?, path: Observed<ObservedString>) -> Observed<SigningIdentity> {
        guard let reading, case let .known(current) = path,
              current == reading.path else { return .unknown(.notReported) }
        return .known(reading.identity)
    }

    static func gap(from last: Date?, to moment: Date, causes: SpanCauses) -> ObservationGap? {
        guard let last, moment > last else { return nil }
        let reason: GapReason? = if causes.contains(.switchedOff) {
            .switchedOff
        } else if causes.contains(.sourceFailed) {
            .sourceFailed
        } else if causes.contains(.overran) || causes.contains(.hitCap) {
            .fellBehind
        } else if causes.contains(.wokeLate) {
            .notRunning
        } else {
            nil
        }
        return reason.flatMap { ObservationGap(from: last, to: moment, reason: $0) }
    }

    static func firstReadings(_ list: ProcessList) -> [ProcessReading] {
        var seen: Set<Int32> = []
        return list.processes.filter { seen.insert($0.pid).inserted }
    }

    enum Status {
        case read(ProcessFacts)
        case gone
        case unread
    }

    static func status(of key: ProcessKey, in list: ProcessList) -> Status {
        guard let reading = firstReadings(list).first(where: { $0.pid == key.pid }) else {
            return list.isComplete ? .gone : .unread
        }
        switch reading.facts {
        case let .success(facts) where facts.key.pid != reading.pid: return .unread
        case let .success(facts): return facts.key == key ? .read(facts) : .gone
        case .failure(.gone): return .gone
        case .failure: return .unread
        }
    }

    /// Notes the keys reported as exited that this look reads alive, and returns them.
    mutating func noteReadAfterExit(_ list: ProcessList, table: ProcessTableState) -> [ProcessKey] {
        // Keys read alive after their exit stay so until the list shows their pid free or held by another key.
        readAfterExit = readAfterExit.filter { key in
            guard let reading = Self.firstReadings(list).first(where: { $0.pid == key.pid }) else {
                return !list.isComplete
            }
            if case let .success(facts) = reading.facts {
                return facts.key == key || facts.key.pid != reading.pid
            }
            return true
        }
        let readAlive: [ProcessKey] = Self.firstReadings(list).compactMap { reading -> ProcessKey? in
            guard case let .success(facts) = reading.facts, facts.key.pid == reading.pid,
                  table.process(facts.key)?.exit != nil || readAfterExit.contains(facts.key)
            else { return nil }
            return facts.key
        }
        readAfterExit.formUnion(readAlive)
        return readAlive
    }
}
