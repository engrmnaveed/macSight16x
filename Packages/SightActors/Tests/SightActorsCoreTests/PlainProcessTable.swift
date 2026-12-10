// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import Testing

/// The table's rule written plainly: every record ever applied, less the ones let go, recomputed whole after each
/// event. Slow, and meant only to be read and compared with.
struct PlainProcessTable {
    let exitedLimit: Int
    let keptAfterExit: TimeInterval
    var all: [ProcessKey: ObservedProcess] = [:]
    var lettingGo: Set<ProcessKey> = []
    var latest: Date?
    var dropped = 0
    var resync: PlainResync?
    /// The parents named by records the owner keeps outside the table.
    var held: Set<ProcessKey> = []

    /// A resync under way, as the plain rule holds it.
    struct PlainResync {
        var moment: Date
        var reported: [ProcessKey: ObservedProcess] = [:]
        var ended: [ProcessKey: ObservedProcess] = [:]
    }

    /// The records the table keeps.
    var kept: [ObservedProcess] {
        all.values.filter { !lettingGo.contains($0.key) }
            .sorted { ($0.key.pid, $0.key.startMicroseconds) < ($1.key.pid, $1.key.startMicroseconds) }
    }

    mutating func apply(_ event: ProcessEvent) -> Set<ProcessKey> {
        if let current = resync {
            return apply(event, inResync: current)
        }
        switch event {
        case let .appeared(process), let .changed(process):
            keep(process)
            note(process.lastSeen)
        case let .exited(process):
            keep(process)
            note(process.exit?.time ?? process.lastSeen)
        case let .gap(gap):
            note(gap.to)
            if gap.reason == .subscriberFellBehind {
                resync = PlainResync(moment: gap.to)
            }
        case .resynchronized:
            return []
        }
        return prune()
    }

    mutating func apply(_ event: ProcessEvent, inResync current: PlainResync) -> Set<ProcessKey> {
        var current = current
        switch event {
        case let .appeared(process): current.reported[process.key] = process
        case let .exited(process): current.ended[process.key] = process
        case let .gap(gap) where gap.reason == .subscriberFellBehind:
            note(gap.to)
            current = PlainResync(moment: gap.to)
        case .resynchronized:
            resync = nil
            for record in kept where record.exit == nil {
                if current.reported[record.key] == nil, current.ended[record.key] == nil {
                    var final = record
                    final.exit = ProcessExit(time: current.moment, isExact: false)
                    all[record.key] = final
                }
            }
            for process in current.reported.values {
                keep(process)
            }
            for process in current.ended.values {
                keep(process)
            }
            return prune()
        default: break
        }
        resync = current
        return []
    }

    /// Keeps a record unless the table holds the process's exit already, or let it go.
    mutating func keep(_ process: ObservedProcess) {
        if lettingGo.contains(process.key) {
            lettingGo.remove(process.key)
            all[process.key] = nil
        }
        if all[process.key]?.exit != nil {
            return
        }
        all[process.key] = process
    }

    /// Holds the parents these outside records name, in place of those held before.
    mutating func hold(namedBy outside: [ObservedProcess]) -> Set<ProcessKey> {
        held = Set(outside.compactMap { record in
            guard case let .known(parent) = record.parent, parent != record.key else { return nil }
            return parent
        })
        return prune()
    }

    mutating func note(_ time: Date) {
        if latest == nil || time > latest! {
            latest = time
        }
    }

    mutating func prune() -> Set<ProcessKey> {
        var released: Set<ProcessKey> = []
        expire(into: &released)
        while true {
            let exits = kept.filter { $0.exit != nil }
            guard exits.count > exitedLimit else { break }
            let first = exits.min {
                ($0.exit!.time, $0.key.pid, $0.key.startMicroseconds)
                    < ($1.exit!.time, $1.key.pid, $1.key.startMicroseconds)
            }!
            lettingGo.insert(first.key)
            released.insert(first.key)
            dropped += 1
            expire(into: &released)
        }
        return released
    }

    /// Lets go of every exit past the time it is kept for that nothing kept names as a parent, until none is left.
    mutating func expire(into released: inout Set<ProcessKey>) {
        guard let latest else { return }
        var changed = true
        while changed {
            changed = false
            let records = kept
            for record in records {
                guard let exit = record.exit, exit.time.addingTimeInterval(keptAfterExit) <= latest else { continue }
                let named = held.contains(record.key)
                    || records.contains { $0.key != record.key && $0.parent == .known(record.key) }
                if !named {
                    lettingGo.insert(record.key)
                    released.insert(record.key)
                    changed = true
                }
            }
        }
    }
}
