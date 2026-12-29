// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet

/// What one round of the fork watch found, read through the seams: the new children, the processes read again, the
/// exits noticed, the sockets, and the signatures a look has told.
public struct RoundFindings: Sendable, Hashable {
    /// The new children, each read at once.
    public var children: [ProcessReading]

    /// The processes read again, by the key each was read for.
    public var rereads: [ProcessKey: ProcessReading]

    /// The processes whose exit the watch noticed.
    public var exits: [ProcessKey]

    /// The sockets of the person's processes the round read.
    public var sockets: [ProcessKey: SocketsReading]

    /// The signatures of the processes read again that a look has told, each with the path it was read for. A round
    /// says no other (`SamplingCore.completeWatchRound(_:read:signatures:endedAt:)`).
    public var signing: [ProcessKey: SignatureReading]

    /// Makes the findings of one round.
    public init(
        children: [ProcessReading] = [],
        rereads: [ProcessKey: ProcessReading] = [:],
        exits: [ProcessKey] = [],
        sockets: [ProcessKey: SocketsReading] = [:],
        signing: [ProcessKey: SignatureReading] = [:]
    ) {
        self.children = children
        self.rereads = rereads
        self.exits = exits
        self.sockets = sockets
        self.signing = signing
    }
}

public extension SamplingState {
    /// Turns one round of the fork watch into the events of both streams: a small look at the few processes the round
    /// read, between two looks (architecture §16.9).
    ///
    /// It keeps the rules of a look for what it read, and says nothing of anything else:
    /// - every event carries the round's one moment, the time it began, after the latest look or round; a round whose
    ///   moment is not after that, or that comes before the first completed look, sends nothing and changes nothing;
    /// - a process's event comes before its descendants', exits included: a parent's exec before the children it
    ///   started, which the same round reports when it lists them;
    /// - a process read again whose facts changed is `changed`; one read gone, read on its pid under another key, or
    ///   whose exit the watch noticed, exits, not exactly; one that could not be read stays as it was;
    /// - a new child is reported if the stream has room, as a look admits, and otherwise waits; a child on a pid the
    ///   stream still gives to a process that exited unseen ends that process first;
    /// - its exits go through the table as a look's do: those subscribers will hold are kept, with their chain of
    ///   parents, so a resync stays in ancestor order; it holds in the table what the last look or round held, and adds
    ///   to it, so the exits subscribers have still to be given stay held without being looked for; a round with no
    ///   process event leaves the table alone;
    /// - connections are compared for the processes whose sockets it read, as a look compares them; the rest stay as
    ///   they are;
    /// - it sends no gap, sets no cause for the next look's, and leaves the latest look's counts as they were: what a
    ///   round misses is what sampling misses.
    mutating func watchRound(
        at moment: Date,
        found: RoundFindings,
        keepingExits: Bool = false
    ) -> LookOutcome {
        guard let processes = roundProcesses(at: moment, found: found, keepingExits: keepingExits) else {
            return .notCompleted
        }
        let connectionEvents = compareRoundConnections(
            processes.census,
            sockets: found.sockets,
            gone: processes.gone,
            at: moment
        )
        lastWatchRound = moment
        return LookOutcome(
            processEvents: processes.events,
            connectionEvents: connectionEvents,
            isCompleted: true,
            counts: nil,
            released: processes.released
        )
    }
}

/// What a round did on the process side: its events, what the table let go of, its census, and the processes it found
/// gone, whose connections its connection pass ends or hands on.
struct RoundProcesses {
    var events: [ProcessEvent]
    var released: [ProcessKey]
    var census: ProcessCensus
    var gone: Set<ProcessKey>
}

extension SamplingState {
    /// The process side of a round (`watchRound`), or `nil`, with nothing changed, when the round may not complete.
    mutating func roundProcesses(
        at moment: Date,
        found: RoundFindings,
        keepingExits: Bool
    ) -> RoundProcesses? {
        guard lastCompletedLook != nil, let latestMoment, moment > latestMoment else { return nil }
        let read = roundCensus(found)
        let census = read.census
        let room = max(0, configuration.openRecordLimit - running.count)
        var pass = RoundPass()
        for key in read.scope.sorted(by: Self.keyOrder) {
            carry(key, census: census, signing: found.signing, at: moment, into: &pass)
        }
        for facts in read.children where running[facts.key] == nil && waiting[facts.key] == nil {
            if table.process(facts.key)?.exit != nil || readAfterExit.contains(facts.key) {
                readAfterExit.insert(facts.key)
                continue
            }
            var record = firstSighting(of: facts, signing: found.signing[facts.key], at: moment)
            if case let .known(named) = record.parent,
               Self.loops(from: named, to: facts.key, parent: { pass.parent(of: $0, in: self) })
            {
                record.parent = .unknown(.notReported)
            }
            pass.candidates[facts.key] = honest(record)
        }
        admit(&pass, room: room)
        let events = AncestorOrder.ordered(pass.exits + pass.changes + pass.appeared) {
            pass.parent(of: $0, in: self)
        }
        // A round with no process event changes nothing in the table, so it holds nothing: holding longer is safe. The
        // parents of what it put to wait are held by the next round that changes the table, or by the next look, which
        // holds the parents of everything waiting.
        unheldWaitingParents.formUnion(pass.waited.compactMap { waiting[$0]?.parent.knownKey })
        let released = events.isEmpty ? [] : holdAndApply(events, keepingExits: keepingExits)
        let gone = Set(pass.exits.compactMap(\.processKey)).union(pass.goneWaiting)
        noteProgramIdentifiers(census.identified)
        for key in gone {
            programIdentifiers[key] = nil
        }
        return RoundProcesses(events: events, released: released, census: census, gone: gone)
    }
}

/// One round's work on the process side, while it is under way.
struct RoundPass {
    var exits: [ProcessEvent] = []
    var changes: [ProcessEvent] = []
    var appeared: [ProcessEvent] = []
    var exited: [ProcessKey: ObservedProcess] = [:]
    var candidates: [ProcessKey: ObservedProcess] = [:]
    var goneWaiting: Set<ProcessKey> = []
    /// The new children it put to wait over the limit.
    var waited: [ProcessKey] = []

    /// The parent a process names, through every record the round and the state know.
    func parent(of key: ProcessKey, in state: SamplingState) -> ProcessKey? {
        let record = candidates[key] ?? state.running[key] ?? exited[key] ?? state.waiting[key]
            ?? state.table.process(key)
        guard let parent = record?.parent.knownKey, parent != key else { return nil }
        return parent
    }
}

/// A round's census of the pids it read, the known processes it can say something about, and the new children it
/// identified.
struct RoundCensus {
    var census: ProcessCensus
    var scope: Set<ProcessKey>
    var children: [ProcessFacts]
}

extension SamplingState {
    /// The round's census. A process read again under another key, or read gone, or whose exit was noticed, is gone; a
    /// new child on a pid the stream still gives to another process makes that process gone too.
    func roundCensus(_ found: RoundFindings) -> RoundCensus {
        var readings: [Int32: ProcessReading] = [:]
        var scope: Set<ProcessKey> = []
        for (key, reading) in found.rereads {
            scope.insert(key)
            switch reading.facts {
            case let .success(facts) where facts.key == key:
                readings[key.pid] = ProcessReading(pid: key.pid, facts: .success(facts))
            case .success, .failure(.gone):
                readings[key.pid] = ProcessReading(pid: key.pid, facts: .failure(.gone))
            case let .failure(failure):
                readings[key.pid] = ProcessReading(pid: key.pid, facts: .failure(failure))
            }
        }
        // The kernel said the process exited: that holds whatever a read of it said.
        for key in found.exits {
            scope.insert(key)
            readings[key.pid] = ProcessReading(pid: key.pid, facts: .failure(.gone))
        }
        var children: [ProcessFacts] = []
        for reading in found.children {
            guard case let .success(facts) = reading.facts, facts.key.pid == reading.pid, readings[reading.pid] == nil
            else { continue }
            readings[reading.pid] = reading
            children.append(facts)
        }
        if !children.isEmpty {
            let pids = Set(children.map(\.key.pid))
            scope.formUnion(running.keys.filter { pids.contains($0.pid) })
            scope.formUnion(waiting.keys.filter { pids.contains($0.pid) })
        }
        let list = ProcessList(processes: readings.values.sorted { $0.pid < $1.pid }, isComplete: false)
        return RoundCensus(census: ProcessCensus(list) { keepingPath($0) }, scope: scope, children: children)
    }

    /// A known process the round can say something about: read again, changed or not; gone; or not read.
    private mutating func carry(
        _ key: ProcessKey,
        census: ProcessCensus,
        signing: [ProcessKey: SignatureReading],
        at moment: Date,
        into pass: inout RoundPass
    ) {
        if let record = running[key] {
            switch census.status(of: key) {
            case let .identified(facts):
                let updated = honest(record.updated(with: facts, signing: signing[key], at: moment))
                if !updated.isSame(as: record) {
                    pass.changes.append(.changed(updated))
                }
                running[key] = updated
            case .gone:
                var final = record
                final.exit = ProcessExit(time: moment, isExact: false)
                final = honest(final)
                running[key] = nil
                pass.exited[key] = final
                pass.exits.append(.exited(final))
            case .unread:
                break
            }
        } else if let record = waiting[key] {
            switch census.status(of: key) {
            case let .identified(facts):
                waiting[key] = honest(record.updated(with: facts, signing: signing[key], at: moment))
            case .gone:
                // It ended while it waited: never reported, open or ended.
                waiting[key] = nil
                pass.goneWaiting.insert(key)
            case .unread:
                break
            }
        }
    }

    /// Admits the round's new children while the stream has room, ancestors first, as a look admits; the rest wait.
    private mutating func admit(_ pass: inout RoundPass, room: Int) {
        let current = pass
        let depth = Self.depths(of: Array(current.candidates.keys)) { current.parent(of: $0, in: self) }
        let queue = current.candidates.values.sorted { lhs, rhs in
            let (left, right) = (depth[lhs.key] ?? 0, depth[rhs.key] ?? 0)
            return left != right ? left < right : Self.processOrder(lhs, rhs)
        }
        for (index, candidate) in queue.enumerated() {
            if index < room {
                running[candidate.key] = candidate
                pass.appeared.append(.appeared(candidate))
            } else {
                waiting[candidate.key] = candidate
                pass.waited.append(candidate.key)
            }
        }
    }

    /// Applies a round's process events to the table, and has it hold, besides what the last look or round had it
    /// hold, this round's exits when subscribers will hold them, the parents of what rounds put to wait since, and the
    /// parents of what it reports, before its events move the table's clock. A round only adds to what the table holds
    /// (`ProcessTableState.holdToo(_:)`), at the cost of what it adds: what the last look held includes every exit a
    /// subscriber had still to be given then, and every exit reported since was held by the look or round that
    /// reported it, so those exits stay held without being looked for in the subscribers' buffers, and the next look
    /// lets go of what is no longer needed. Returns the keys the table let go of.
    private mutating func holdAndApply(_ events: [ProcessEvent], keepingExits: Bool) -> [ProcessKey] {
        let exits = keepingExits ? events.filter(\.isExit).compactMap(\.processKey) : []
        let reported = events.compactMap { event -> ProcessKey? in
            if case let .appeared(process) = event {
                process.parent.knownKey
            } else {
                nil
            }
        }
        var released = table.holdToo(exits + unheldWaitingParents.sorted(by: Self.keyOrder) + reported)
        unheldWaitingParents = []
        for event in events {
            released += table.apply(event)
        }
        return released
    }
}
