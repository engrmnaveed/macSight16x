// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
import SightSampling

extension SampledWorld {
    /// The pass's look against the plain rules: the same events (in any order), the same counts, the same state.
    mutating func compare(_ outcome: LookOutcome, _ expected: PlainSampler.Expected) {
        let place = "seed \(seed), look \(looks)"
        if outcome.isCompleted != expected.isCompleted || outcome.counts != expected.counts {
            mismatches.append("\(place): completion or counts differ")
        }
        if !Self.sameEvents(outcome.processEvents, expected.processEvents) {
            mismatches.append("\(place): process events differ")
        }
        let blanked = outcome.connectionEvents.map(Self.blanked)
        if !Self.sameEvents(blanked, expected.connectionEvents) {
            mismatches.append("\(place): connection events differ")
        }
        let plainRunning = plain.running.values.sorted { ($0.key.pid, $0.key.startMicroseconds) < (
            $1.key.pid,
            $1.key.startMicroseconds
        ) }
        let plainWaiting = plain.waiting.values.sorted { ($0.key.pid, $0.key.startMicroseconds) < (
            $1.key.pid,
            $1.key.startMicroseconds
        ) }
        if state.runningProcesses != plainRunning || state.processesWaiting != plainWaiting {
            mismatches.append("\(place): the processes held differ")
        }
        let open = state.openConnections.map { Self.blanked(.appeared($0)) }
        if !Self.sameEvents(open, plain.open.values.map { .appeared($0) })
            || state.connectionsWaiting != plain.waitingConnections.values.sorted(by: PlainSampler.admissionOrder)
        {
            mismatches.append("\(place): the connections held differ")
        }
        if plain.open.contains(where: { key, record in record.process != .known(key.process) }) {
            cases.insert("a shared socket handed on to another holder")
        }
        if plain.keptForUnreadHolder > 0 {
            cases.insert("a connection kept for a holder that could not be read")
        }
        cases.formUnion(plain.cases)
    }

    /// Each open, sighted connection the reader holds has as its last sighting the later of its `lastSeen` and the
    /// latest look, at or after its first sighting, and the plain rules saw it at that moment.
    mutating func checkLastSightings() {
        let place = "seed \(seed), look \(looks)"
        for (record, sighting) in reader.lastSightings {
            if sighting < record.firstSeen {
                mismatches.append("\(place): a last sighting before the first")
            }
            let seen = plain.open.values.contains { plain in
                plain.process == record.process && plain.transport == record.transport && plain.local == record.local
                    && plain.remote == record.remote && plain.firstSeen == record.firstSeen
                    && plain.sighted == true && plain.lastSeen == sighting
            }
            if !seen {
                mismatches.append("\(place): a last sighting the plain rules did not see")
            }
            if sighting > record.lastSeen {
                cases.insert("a sighted connection last seen at the latest look")
            }
        }
    }

    static func sameEvents<Event: Equatable>(_ actual: [Event], _ expected: [Event]) -> Bool {
        guard actual.count == expected.count else { return false }
        var left = expected
        for event in actual {
            guard let index = left.firstIndex(of: event) else { return false }
            left.remove(at: index)
        }
        return left.isEmpty
    }

    static func blanked(_ event: ConnectionEvent) -> ConnectionEvent {
        switch event {
        case var .appeared(record):
            record.id = PlainSampler.blankID
            return .appeared(record)
        case var .updated(record):
            record.id = PlainSampler.blankID
            return .updated(record)
        case var .ended(record):
            record.id = PlainSampler.blankID
            return .ended(record)
        case .gap, .resynchronized, .lookedAt:
            return event
        }
    }

    /// A subscriber that joined at the last completed look: its opening and what followed keep both contracts.
    mutating func checkLateSubscriber(_ processEvents: [ProcessEvent], _ connectionEvents: [ConnectionEvent]) {
        let place = "seed \(seed), subscriber joining before look \(looks)"
        let processes = ProcessStreamAudit.violations(
            in: processEvents,
            capabilities: .sampling,
            personUserID: Fixture.person,
            finished: true
        )
        let connections = ConnectionStreamAudit.violations(
            in: connectionEvents,
            capabilities: .sampling,
            finished: true
        )
        lateSubscribers += processes.map { "\(place): process event \($0.index): \($0.rule)" }
        lateSubscribers += connections.map { "\(place): connection event \($0.index): \($0.rule)" }
        if state.lastCompletedLook != nil {
            cases.insert("a subscriber joined between looks")
        }
    }

    /// Both audits, the look's one moment, and no fact the world did not hold.
    mutating func check(_ outcome: LookOutcome, at moment: Date) {
        for event in outcome.processEvents {
            processLog.append(event)
            processAudit.check(event)
            checkProcessEvent(event, at: moment)
        }
        for event in outcome.connectionEvents {
            connectionAudit.check(event)
            checkConnectionEvent(event, at: moment)
        }
        // A path the look read or kept is that of the program the process runs now, and of none it ran before.
        for process in state.runningProcesses where process.lastSeen == moment {
            if case let .known(path) = process.executablePath, let now = mac.alive[process.key.pid],
               now.key == process.key, path.untrusted != SimulatedMac.path(now.program)
            {
                let place = "seed \(seed), look \(looks), pid \(process.key.pid)"
                madeUp.append("\(place): the path of a program it no longer runs")
            }
        }
        // The opening was delivered before the first look, and a look's events never leave a run under way.
        processAudit.finish()
        connectionAudit.finish()
        if let counts = outcome.counts {
            if counts.processesReadAfterExit > 0 {
                cases.insert("read alive after its exit")
            }
            if counts.unidentifiedProcesses > 0 {
                cases.insert("a listed process could not be identified")
            }
            if counts.unreadableProcesses > 0 {
                cases.insert("counted as could not be read")
            }
            if counts.processListHitCap || counts.socketsHitCap {
                cases.insert("a look hit a cap")
            }
            if counts.processesOverLimit > 0 || counts
                .connectionsOverLimit > 0
            {
                cases.insert("records over the limit")
            }
        }
    }

    mutating func checkProcessEvent(_ event: ProcessEvent, at moment: Date) {
        let place = "seed \(seed), look \(looks)"
        switch event {
        case let .gap(gap):
            if gap.to != moment {
                mismatches.append("\(place): a gap that does not end at its look")
            }
            cases.insert("gap: \(gap.reason)")
        case .resynchronized, .firstPassEnded:
            // The pass sends neither: the core gives each subscriber the end of the first pass after its look's events.
            mismatches.append("\(place): a marker or the end of the first pass from the provider's own pass")
        case let .appeared(process), let .changed(process), let .exited(process):
            let time = process.exit?.time ?? process.lastSeen
            if time != moment {
                mismatches.append("\(place): an event not at its look's moment")
            }
            checkFacts(of: process)
            noteCases(of: event, process)
        }
    }

    /// Which hard cases a process event shows.
    mutating func noteCases(of event: ProcessEvent, _ process: ObservedProcess) {
        switch event {
        case .appeared:
            if let previous = reportedPIDs[process.key.pid], previous != process.key {
                cases.insert("pid reused")
            }
            reportedPIDs[process.key.pid] = process.key
            if process.firstSeen < process.lastSeen {
                cases.insert("admitted after waiting")
            }
            reportedPaths[process.key] = process.executablePath
        case .changed:
            if case let .known(path) = process.executablePath, case let .known(before)? = reportedPaths[process.key],
               before != path
            {
                cases.insert("program replaced")
            }
            reportedPaths[process.key] = process.executablePath
        case .exited:
            if state.runningProcesses.contains(where: { $0.parent == .known(process.key) }) {
                cases.insert("parent exits before its children")
            }
            reportedPaths[process.key] = nil
        case .gap, .resynchronized, .firstPassEnded:
            break
        }
    }

    mutating func checkFacts(of process: ObservedProcess) {
        let place = "seed \(seed), look \(looks), pid \(process.key.pid)"
        guard let history = mac.history[process.key] else {
            madeUp.append("\(place): a process the world never had")
            return
        }
        if case let .known(path) = process.executablePath, !history.paths.contains(path.untrusted) {
            madeUp.append("\(place): a path it never ran")
        }
        if case let .known(folder) = process.workingDirectory, !history.folders.contains(folder.untrusted) {
            madeUp.append("\(place): a folder it never worked in")
        }
        if case let .known(owner) = process.ownerUserID, !history.owners.contains(owner) {
            madeUp.append("\(place): an owner it never had")
        }
        if case let .known(parent) = process.parent, !history.parents.contains(parent) {
            madeUp.append("\(place): a parent it never had")
        }
        if case let .known(signing) = process.signing, case let .known(path) = process.executablePath,
           let program = SimulatedMac.programs.indices.first(where: { SimulatedMac.path($0) == path.untrusted }),
           signing != SimulatedMac.signing(program)
        {
            madeUp.append("\(place): a signature of another program than its path's")
        }
        if case let .known(signing) = process.signing, !history.signings.contains(signing) {
            madeUp.append("\(place): a signature it never had")
        }
    }

    /// A connection event reports its look's moment, but for the update of a connection no longer sighted, whose last
    /// real sighting came before the look that could not tell; and every record says whether it is sighted.
    mutating func checkMoment(of event: ConnectionEvent, _ connection: ObservedConnection, at moment: Date) {
        let place = "seed \(seed), look \(looks)"
        let time = connection.end?.time ?? connection.lastSeen
        if case .updated = event, connection.sighted == false {
            if time >= moment {
                mismatches.append("\(place): a connection no longer sighted, last seen at or after its look")
            }
        } else if time != moment {
            mismatches.append("\(place): a connection event not at its look's moment")
        }
        if connection.sighted == nil {
            mismatches.append("\(place): a sampled connection that does not say whether it is sighted")
        }
    }

    mutating func checkConnectionEvent(_ event: ConnectionEvent, at moment: Date) {
        let place = "seed \(seed), look \(looks)"
        switch event {
        case let .gap(gap):
            if gap.to != moment {
                mismatches.append("\(place): a connection gap that does not end at its look")
            }
        case .resynchronized, .lookedAt:
            // The pass sends neither: the core gives each subscriber a look's `lookedAt` after the pass's events.
            mismatches.append("\(place): a marker or a look from the provider's own pass")
        case let .appeared(connection), let .updated(connection), let .ended(connection):
            checkMoment(of: event, connection, at: moment)
            if case .ended = event {
                cases.insert("connection ended between looks")
            }
            if connection.direction == .known(.inbound) {
                cases.insert("inbound connection reported")
            }
            guard case let .known(key) = connection.process, case let .known(local) = connection.local,
                  case let .known(remote) = connection.remote, case let .known(direction) = connection.direction,
                  let history = mac.history[key]
            else {
                madeUp.append("\(place): a connection with no process the world had")
                return
            }
            let held = history.sockets.filter { identity, _ in
                identity.transport == connection.transport && identity.local == local && identity.remote == remote
            }
            if held.isEmpty {
                madeUp.append("\(place): a connection its process never had")
            } else if case .appeared = event, !held.values.contains(direction) {
                // The direction is inferred, and may be wrong (`Coverage.inferred`): an accepted connection whose
                // process no longer listens, or that a child holds after a fork, reads as outbound.
                cases.insert("inferred direction differs from the truth")
            }
        }
    }
}
