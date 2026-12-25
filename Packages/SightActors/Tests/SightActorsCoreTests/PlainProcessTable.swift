// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import Testing

/// The table's rule written plainly: every record ever applied, less the ones let go, recomputed whole at each step.
/// Slow, and meant only to be read and compared with.
///
/// Exits go for their time only when an event of a later moment begins that moment, before the event is taken: then
/// every exit nothing names that is past its time at that moment, or was found past it before, goes, until none is
/// left. Inside a moment only the limit lets exits go, and the owner's hold lets go what was found past its time and
/// that nothing names.
struct PlainProcessTable {
    let exitedLimit: Int
    let keptAfterExit: TimeInterval
    var all: [ProcessKey: ObservedProcess] = [:]
    /// Every record kept of each process, in order, since the table came to hold it.
    var said: [ProcessKey: [ObservedProcess]] = [:]
    var lettingGo: Set<ProcessKey> = []
    var latest: Date?
    var dropped = 0
    var resync: PlainResync?
    /// The parents named by records the owner keeps outside the table.
    var held: Set<ProcessKey> = []
    /// Exits found past their time when a moment began, and kept then because something named them.
    var pastTime: Set<ProcessKey> = []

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
        var released = begin(event)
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
        case let .firstPassEnded(moment):
            note(moment)
        case .resynchronized:
            return released
        }
        released.formUnion(limit())
        return released
    }

    mutating func apply(_ event: ProcessEvent, inResync current: PlainResync) -> Set<ProcessKey> {
        var current = current
        var released: Set<ProcessKey> = []
        switch event {
        case let .appeared(process): current.reported[process.key] = process
        case let .exited(process): current.ended[process.key] = process
        case let .gap(gap) where gap.reason == .subscriberFellBehind:
            released = begin(event)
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
            return limit()
        default: break
        }
        resync = current
        return released
    }

    /// Keeps a record unless the table holds the process's exit already, or let it go.
    mutating func keep(_ process: ObservedProcess) {
        if lettingGo.contains(process.key) {
            lettingGo.remove(process.key)
            all[process.key] = nil
            said[process.key] = nil
        }
        if all[process.key]?.exit != nil {
            return
        }
        all[process.key] = process
        said[process.key, default: []].append(process)
    }

    /// Holds these keys for the owner, in place of those held before, and lets go of what was found past its time and
    /// that nothing names now.
    mutating func hold(_ keys: Set<ProcessKey>) -> Set<ProcessKey> {
        held = keys
        var released: Set<ProcessKey> = []
        sweep(into: &released) { [pastTime] in pastTime.contains($0.key) }
        return released.union(limit())
    }

    mutating func note(_ time: Date) {
        if latest == nil || time > latest! {
            latest = time
        }
    }

    static func moment(of event: ProcessEvent) -> Date? {
        switch event {
        case let .appeared(process), let .changed(process): process.lastSeen
        case let .exited(process): process.exit?.time ?? process.lastSeen
        case let .gap(gap): gap.to
        case let .firstPassEnded(moment): moment
        case .resynchronized: nil
        }
    }

    /// If the event begins a later moment: every exit nothing names that is past its time then, or was found past it
    /// before, goes, until none is left; those past their time that are still named are found past it.
    mutating func begin(_ event: ProcessEvent) -> Set<ProcessKey> {
        guard let moment = Self.moment(of: event), latest == nil || moment > latest! else { return [] }
        var released: Set<ProcessKey> = []
        let keptAfterExit = keptAfterExit
        let isPast = { (record: ObservedProcess) in
            record.exit.map { $0.time.addingTimeInterval(keptAfterExit) <= moment } ?? false
        }
        sweep(into: &released) { [pastTime] in pastTime.contains($0.key) || isPast($0) }
        for record in kept where isPast(record) {
            pastTime.insert(record.key)
        }
        return released
    }

    /// The oldest exits go while there are more than the limit, each counted. Nothing else goes with them.
    mutating func limit() -> Set<ProcessKey> {
        var released: Set<ProcessKey> = []
        while true {
            let exits = kept.filter { $0.exit != nil }
            guard exits.count > exitedLimit else { break }
            let first = exits.min {
                ($0.exit!.time, $0.key.pid, $0.key.startMicroseconds)
                    < ($1.exit!.time, $1.key.pid, $1.key.startMicroseconds)
            }!
            letGo(first.key, into: &released)
            dropped += 1
        }
        return released
    }

    /// Lets go of every exit that may go and that nothing kept names, until none is left.
    mutating func sweep(into released: inout Set<ProcessKey>, mayGo: (ObservedProcess) -> Bool) {
        var changed = true
        while changed {
            changed = false
            let records = kept
            for record in records where record.exit != nil && mayGo(record) {
                let named = held.contains(record.key)
                    || records.contains { $0.key != record.key && $0.parent == .known(record.key) }
                if !named {
                    letGo(record.key, into: &released)
                    changed = true
                }
            }
        }
    }

    mutating func letGo(_ key: ProcessKey, into released: inout Set<ProcessKey>) {
        lettingGo.insert(key)
        released.insert(key)
        pastTime.remove(key)
    }
}
