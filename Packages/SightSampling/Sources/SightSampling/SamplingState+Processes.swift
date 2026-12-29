// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

extension SamplingState {
    /// How far a walk up the parent links goes before it gives up: as far as the stream audit looks for ancestors
    /// (`ProcessStreamAudit.ancestorLimit`), so a loop in bad records ends and a real chain is never cut short.
    static let parentWalkLimit = 1024

    /// Compares the processes a look identified with what the stream has reported, and returns the look's process
    /// events, ancestors first.
    ///
    /// - A reported process the look read again stays running; a fact that changed, other than `lastSeen`, is a
    ///   `changed`. Its parent and its first sighting stay as first reported.
    /// - A reported process the look found gone exits, not exactly, at the look's moment, its final record carrying
    ///   its last sighting. One the look could not read stays as it was.
    /// - A process the look saw for the first time, or one waiting over the limit that is still there, is admitted if
    ///   the stream has room: up to the limit less what was open after the look before, so the room an exit frees is
    ///   used from the next look. Oldest first by first sighting, ancestors first among equals. The rest wait. A
    ///   waiting process that is gone is dropped, never reported.
    mutating func compareProcesses(
        _ census: ProcessCensus,
        signing: [ProcessKey: SignatureReading],
        at moment: Date
    ) -> [ProcessEvent] {
        let room = max(0, configuration.openRecordLimit - running.count)
        var pass = ProcessPass(table: table)
        // A key read alive after its exit stays one until a look's list shows its pid free or held by another key.
        pass.readAfterExit = readAfterExit.filter { census.mayStillBe($0) }
        carryRunning(census, signing: signing, at: moment, into: &pass)
        carryWaiting(census, signing: signing, at: moment, into: &pass)
        addFirstSightings(census, signing: signing, at: moment, into: &pass)
        pass.admit(room: room, at: moment)
        running = pass.nextRunning
        waiting = pass.nextWaiting
        noteProgramIdentifiers(census.identified)
        programIdentifiers = programIdentifiers.filter { running[$0.key] != nil || waiting[$0.key] != nil }
        readAfterExit = pass.readAfterExit
        readAfterExitCount = pass.readAfterExitCount
        return AncestorOrder.ordered(pass.exits + pass.changes + pass.appeared) { pass.parent(of: $0) }
    }

    /// The reported processes: read again, found gone, or not read.
    private func carryRunning(
        _ census: ProcessCensus,
        signing: [ProcessKey: SignatureReading],
        at moment: Date,
        into pass: inout ProcessPass
    ) {
        pass.nextRunning.reserveCapacity(running.count)
        // In any order: the events found are put in order of key below, so the order does not depend on the table's.
        defer {
            pass.exits.sort(by: Self.eventOrder)
            pass.changes.sort(by: Self.eventOrder)
        }
        for (key, record) in running {
            switch census.status(of: key) {
            case let .identified(facts) where record.says(facts, signing: signing[key]):
                // Nothing changed, as most looks find: the record as it stands, seen again. It is already held to the
                // table, and holding it again would give the same record.
                var seen = record
                seen.lastSeen = moment
                pass.nextRunning[key] = seen
            case let .identified(facts):
                let updated = honest(record.updated(with: facts, signing: signing[key], at: moment))
                if !updated.isSame(as: record) {
                    pass.changes.append(.changed(updated))
                }
                pass.nextRunning[key] = updated
            case .gone:
                var final = record
                final.exit = ProcessExit(time: moment, isExact: false)
                final = honest(final)
                pass.exited[key] = final
                pass.exits.append(.exited(final))
            case .unread:
                pass.nextRunning[key] = record
            }
        }
    }

    /// The processes waiting over the limit: still there and a candidate for admission, gone and dropped, or not read
    /// and still waiting.
    private func carryWaiting(
        _ census: ProcessCensus,
        signing: [ProcessKey: SignatureReading],
        at moment: Date,
        into pass: inout ProcessPass
    ) {
        for key in waiting.keys.sorted(by: Self.keyOrder) {
            guard let record = waiting[key] else { continue }
            switch census.status(of: key) {
            case let .identified(facts):
                pass.candidates[key] = honest(record.updated(with: facts, signing: signing[key], at: moment))
            case .gone:
                // It ended while it waited: never reported, open or ended.
                break
            case .unread:
                pass.nextWaiting[key] = record
            }
        }
    }

    /// The processes the look saw for the first time. A parent that would make a loop is not kept. A key the table
    /// holds as exited is never reported again: an earlier reading said it was gone, and it is counted instead.
    private func addFirstSightings(
        _ census: ProcessCensus,
        signing: [ProcessKey: SignatureReading],
        at moment: Date,
        into pass: inout ProcessPass
    ) {
        for facts in census.identified where running[facts.key] == nil && waiting[facts.key] == nil {
            if table.process(facts.key)?.exit != nil || pass.readAfterExit.contains(facts.key) {
                pass.readAfterExit.insert(facts.key)
                pass.readAfterExitCount += 1
                continue
            }
            var record = firstSighting(of: facts, signing: signing[facts.key], at: moment)
            if case let .known(named) = record.parent,
               Self.loops(from: named, to: facts.key, parent: { pass.parent(of: $0) })
            {
                record.parent = .unknown(.notReported)
            }
            pass.candidates[facts.key] = honest(record)
        }
    }

    /// Events by the key of the process they report, by pid and then start time.
    static func eventOrder(_ lhs: ProcessEvent, _ rhs: ProcessEvent) -> Bool {
        guard let left = lhs.processKey, let right = rhs.processKey else { return false }
        return keyOrder(left, right)
    }

    /// A record held to the provider's process table.
    func honest(_ process: ObservedProcess) -> ObservedProcess {
        configuration.processCapabilities.honest(process, personUserID: configuration.personUserID)
    }

    /// The record of a process seen for the first time at `moment`.
    func firstSighting(of facts: ProcessFacts, signing: SignatureReading?, at moment: Date) -> ObservedProcess {
        ObservedProcess(
            key: facts.key,
            source: configuration.processCapabilities.provider,
            parent: facts.parent,
            ownerUserID: facts.ownerUserID,
            executablePath: facts.executablePath,
            name: facts.name,
            signing: signing?.identity(forPath: facts.executablePath).map { .known($0) } ?? .unknown(.notReported),
            workingDirectory: facts.workingDirectory,
            // No documented call reports it (decision #15).
            responsible: .unknown(.notCovered),
            firstSeen: moment,
            lastSeen: moment,
            exit: nil
        )
    }

    /// Whether walking up from `start` reaches `target`: a parent named for a new process that would make a loop.
    static func loops(from start: ProcessKey, to target: ProcessKey, parent: (ProcessKey) -> ProcessKey?) -> Bool {
        var current: ProcessKey? = start
        var steps = 0
        while let key = current, steps <= parentWalkLimit {
            if key == target {
                return true
            }
            current = parent(key)
            steps += 1
        }
        return false
    }

    /// How many known ancestors each process has, each chain walked once.
    static func depths(of keys: [ProcessKey], parent: (ProcessKey) -> ProcessKey?) -> [ProcessKey: Int] {
        var depth: [ProcessKey: Int] = [:]
        for key in keys where depth[key] == nil {
            var path: [ProcessKey] = []
            var seen: Set<ProcessKey> = []
            var current: ProcessKey? = key
            var base = 0
            while let next = current, path.count <= parentWalkLimit {
                if let known = depth[next] {
                    base = known + 1
                    break
                }
                guard seen.insert(next).inserted else { break }
                path.append(next)
                current = parent(next)
            }
            for (offset, passed) in path.reversed().enumerated() {
                depth[passed] = base + offset
            }
        }
        return depth
    }
}

/// One look's work on the process side, while it is under way.
struct ProcessPass {
    let table: ProcessTableState
    var exits: [ProcessEvent] = []
    var changes: [ProcessEvent] = []
    var appeared: [ProcessEvent] = []
    var nextRunning: [ProcessKey: ObservedProcess] = [:]
    var exited: [ProcessKey: ObservedProcess] = [:]
    var candidates: [ProcessKey: ObservedProcess] = [:]
    var nextWaiting: [ProcessKey: ObservedProcess] = [:]
    /// Keys the stream already reported as exited and not yet found gone, and how many this look read alive.
    var readAfterExit: Set<ProcessKey> = []
    var readAfterExitCount = 0

    /// The parent a process names, through every record the look knows: running, exited, new, waiting, or kept in the
    /// table.
    func parent(of key: ProcessKey) -> ProcessKey? {
        let record = nextRunning[key] ?? exited[key] ?? candidates[key] ?? nextWaiting[key] ?? table.process(key)
        guard let parent = record?.parent.knownKey, parent != key else { return nil }
        return parent
    }

    /// Admits the candidates while there is room, oldest first by first sighting and ancestors first among equals,
    /// with the look's moment as their last sighting. The rest wait.
    mutating func admit(room: Int, at moment: Date) {
        let depth = SamplingState.depths(of: Array(candidates.keys)) { parent(of: $0) }
        let queue = candidates.values.sorted { lhs, rhs in
            if lhs.firstSeen != rhs.firstSeen {
                return lhs.firstSeen < rhs.firstSeen
            }
            let (left, right) = (depth[lhs.key] ?? 0, depth[rhs.key] ?? 0)
            return left != right ? left < right : SamplingState.processOrder(lhs, rhs)
        }
        for (index, candidate) in queue.enumerated() {
            if index < room {
                var record = candidate
                record.lastSeen = moment
                nextRunning[record.key] = record
                appeared.append(.appeared(record))
            } else {
                nextWaiting[candidate.key] = candidate
            }
        }
    }
}

extension ObservedProcess {
    /// The record as a look read it again: the facts of the look, the signature known now, and the look's moment as
    /// its last sighting. The key, the parent and the first sighting stay.
    func updated(with facts: ProcessFacts, signing: SignatureReading?, at moment: Date) -> ObservedProcess {
        var record = self
        record.ownerUserID = facts.ownerUserID
        record.executablePath = facts.executablePath
        record.name = facts.name
        record.workingDirectory = facts.workingDirectory
        record.signing = signing?.identity(forPath: facts.executablePath).map { .known($0) } ?? .unknown(.notReported)
        record.lastSeen = moment
        return record
    }

    /// Whether the record already says what a look read: the same owner, path, short name and folder, and the same
    /// signature for that path. Then the look changes nothing but its last sighting.
    func says(_ facts: ProcessFacts, signing: SignatureReading?) -> Bool {
        let signature: Observed<SigningIdentity> = signing?.identity(forPath: facts.executablePath)
            .map { .known($0) } ?? .unknown(.notReported)
        return ownerUserID == facts.ownerUserID && executablePath == facts.executablePath && name == facts.name
            && workingDirectory == facts.workingDirectory && self.signing == signature
    }

    /// Whether two records say the same, apart from the last sighting.
    func isSame(as other: ObservedProcess) -> Bool {
        var aligned = other
        aligned.lastSeen = lastSeen
        return aligned == self
    }
}

extension Observed<ProcessKey> {
    /// The key, if known.
    var knownKey: ProcessKey? {
        if case let .known(key) = self {
            key
        } else {
            nil
        }
    }
}
