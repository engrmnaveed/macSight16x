// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The process table one consumer of a process stream keeps: every running process, and for a while the processes
/// that exited, so that the lineage resolver can still walk through them.
///
/// It is a pure value. It applies the events of one `ProcessProvider` stream in order, and reads nothing else: the
/// stream's own moments are its clock. It keeps:
/// - every process the stream reports running;
/// - an exited process's final record while some record it keeps names that process as its parent, so a running
///   process's chain of parents stays whole, and for at least `keptAfterExit` after its exit, so a process can still
///   be asked about after a short life (nothing orders the connection stream against this one). A record its owner
///   says it still needs is kept the same way, as if a record named it (`hold(_:)`);
/// - at most `exitedLimit` exited records. Past that it lets go of the exit that came first, even one still named as
///   a parent, held by its owner, or still within `keptAfterExit`, and counts it in `exitsDroppedAtLimit`;
/// - with each record, the few programs the process ran before the one it gives (`past(of:)`).
///
/// It lets an exit go for its time only when an event of a moment later than any before begins that moment: before it
/// takes that event, it lets go of every exit nothing names whose `keptAfterExit` is up at that moment. A parent past
/// its time that a drop at the limit, or a record that now names another parent, leaves with nothing naming it stays
/// until the next moment begins, or until its owner's next `hold(_:)`. So what the events of one moment find in the
/// table, and what it holds after them, does not depend on the order they came in.
///
/// Each event it applies returns the keys it let go of: nothing can ask about those processes after that, so their
/// owner forgets them (`AttributionMemory.forget`). The sampling provider and the sessions (M2-06) share this type.
public struct ProcessTableState: ProcessTable, Sendable, Equatable {
    /// How many exited records a table keeps unless told otherwise.
    ///
    /// A bound, so that a burst of short-lived processes (a build that starts thousands of compilers) cannot grow the
    /// table without limit. An attribution memory that is to drop nothing still asked about needs room for the
    /// system's limit on processes plus this many, or for twice that if its owner remembers what is new before it
    /// forgets what is gone (actors-and-agents §2, Memory).
    public static let defaultExitedLimit = 4096

    /// How long a table keeps an exited record that nothing names as a parent, unless told otherwise.
    ///
    /// A minute: twelve looks of the sampling provider at its slowest rate, and the span of one of the store's rows,
    /// so a connection of a short-lived process that is reported after the process's exit can still be attributed.
    public static let defaultKeptAfterExit: Duration = .seconds(60)

    /// The most exited records this table keeps.
    public let exitedLimit: Int

    /// How long after its exit, in the stream's time, this table keeps a record that nothing names as a parent.
    public let keptAfterExit: Duration

    /// How many exited records the table let go of early since it was made, because it held `exitedLimit` of them:
    /// every exit let go at the limit, whatever kept it, a parent's link, its owner's hold (`hold(_:)`) or its time
    /// after exit. Above zero, a walk up from a running process may have lost a parent the provider still reports, or
    /// the table's owner may have lost a record it held for another reason, such as a process read alive after its
    /// exit; the count does not say which.
    public private(set) var exitsDroppedAtLimit = 0

    /// The latest moment the stream has reported, a gap's end included: the clock the table keeps time by.
    public private(set) var latest: Date?

    /// Every record the table holds, by key.
    private var records: [ProcessKey: ObservedProcess] = [:]
    /// What the processes that left a program were before, by key: kept as long as the process's record.
    private var pasts: [ProcessKey: ProcessPast] = [:]
    /// How many records name each key as their parent: those the table holds, and those its owner keeps outside it.
    private var namedAsParent: [ProcessKey: Int] = [:]
    /// The processes the owner said it still needs, as it last said.
    private var heldByOwner: Set<ProcessKey> = []
    /// Exited records still within `keptAfterExit`, oldest exit first.
    private var recentExits: [ExitOrder] = []
    /// Exited records past `keptAfterExit` that a record names as its parent, oldest exit first.
    private var heldExits: [ExitOrder] = []
    /// Those of `heldExits` that nothing names any more, let go when the next moment begins.
    private var unnamedHeld: Set<ProcessKey> = []
    /// A resync under way: what it has reported so far, applied whole at its marker.
    private var resync: Resync?

    /// Makes an empty table that keeps at most `exitedLimit` exited records, and each for at least `keptAfterExit`.
    /// A limit below one is raised to one, and a time below zero to zero.
    public init(exitedLimit: Int = Self.defaultExitedLimit, keptAfterExit: Duration = Self.defaultKeptAfterExit) {
        self.exitedLimit = max(1, exitedLimit)
        self.keptAfterExit = max(.zero, keptAfterExit)
    }

    /// The record for this process, or `nil` if the table has none.
    public func process(_ key: ProcessKey) -> ObservedProcess? {
        records[key]
    }

    /// The programs this process left while the table held its record, or nothing kept if it holds none.
    public func past(of key: ProcessKey) -> ProcessPast {
        pasts[key] ?? (records[key] == nil ? .notKept : .nothingLeft)
    }

    /// How many records the table holds.
    public var count: Int {
        records.count
    }

    /// Whether the table holds no record.
    public var isEmpty: Bool {
        records.isEmpty
    }

    /// How many of them are of processes that have exited.
    public var exitedCount: Int {
        recentExits.count + heldExits.count
    }

    /// The keys of the exited records it holds, the exit that came first first.
    public var exitedKeys: [ProcessKey] {
        (heldExits + recentExits).sorted().map(\.key)
    }

    /// How many of them are of processes still running.
    public var runningCount: Int {
        records.count - exitedCount
    }

    /// Every record, in order of pid and then start time.
    public var processes: [ObservedProcess] {
        records.values.sorted { ($0.key.pid, $0.key.startMicroseconds) < ($1.key.pid, $1.key.startMicroseconds) }
    }

    /// Whether a resync is under way: the table applies it whole when its marker comes.
    public var isResynchronizing: Bool {
        resync != nil
    }
}

public extension ProcessTableState {
    /// Applies the stream's next event, and returns the keys of the records it let go of, in the order it let them go.
    ///
    /// - An event of a moment later than any before begins that moment: first the table lets go of what is past its
    ///   time at that moment and nothing names, then it takes the event.
    /// - `appeared` and `changed` keep the record as the process stands; `exited` keeps its final record.
    /// - A gap moves the table's time to the gap's end. A gap with the reason `subscriberFellBehind` starts a resync,
    ///   and voids one under way: the table holds the resync's records until its marker, then applies them whole.
    ///   A process it held as running that the resync neither reported again nor ended exited inside the gap: the
    ///   table gives it an exit at the gap's end, not exact, the moment the stream told it so.
    /// - Nothing reported for a process after its exit brings it back while the table keeps its final record.
    /// - The end of the first pass moves the table's time, and changes no record.
    @discardableResult
    mutating func apply(_ event: ProcessEvent) -> [ProcessKey] {
        if resync != nil {
            return applyInResync(event)
        }
        var released = beginMoment(of: event)
        switch event {
        case let .appeared(process), let .changed(process):
            keepRunning(process)
            advance(to: process.lastSeen)
        case let .exited(process):
            keepExited(process)
            advance(to: process.exit?.time ?? process.lastSeen)
        case let .gap(gap):
            advance(to: gap.to)
            if gap.reason.startsResync {
                resync = Resync(moment: gap.to)
            }
        case let .firstPassEnded(moment):
            advance(to: moment)
        case .resynchronized:
            return released
        }
        released += pruneAtLimit()
        return released
    }

    /// Keeps the exited records of these processes, which the table's owner still needs, as if a record it keeps named
    /// each of them, and returns the keys it let go of because the owner no longer needs them.
    ///
    /// The sampling provider keeps two kinds this way: the parents of the processes waiting over its open-record
    /// limit, which are not in the stream yet but whose chain must stay whole until they are; and processes reported
    /// as exited that are still read alive, whose children must still find them. Each call replaces the keys given
    /// before. A key the table no longer holds is not brought back. It takes effect at once: every exit held past its
    /// time that nothing names now is let go, one that a drop at the limit left with nothing naming it included.
    @discardableResult
    mutating func hold(_ keys: some Sequence<ProcessKey>) -> [ProcessKey] {
        let held = Set(keys)
        for added in held.subtracting(heldByOwner) {
            name(added)
        }
        let removed = heldByOwner.subtracting(held)
        heldByOwner = held
        for key in removed {
            unname(parent: .known(key), of: nil)
        }
        var released: [ProcessKey] = []
        letGoUnnamedHeld(into: &released)
        return released + pruneAtLimit()
    }

    /// Keeps the exited records of these processes too, as `hold(_:)` does, without letting go of what the owner said
    /// it needs before, and returns the keys it let go of for other reasons. For an owner that only adds to what it
    /// holds between two calls of `hold(_:)`, which says it all again: its cost is the number of keys given, not the
    /// number held. A key the table no longer holds is not brought back. A key given that was left with nothing naming
    /// it, to be let go when the next moment begins, is kept. It names nothing less, so it lets go only at the limit.
    @discardableResult
    mutating func holdToo(_ keys: some Sequence<ProcessKey>) -> [ProcessKey] {
        for key in keys where heldByOwner.insert(key).inserted {
            name(key)
        }
        return pruneAtLimit()
    }
}

private extension ProcessTableState {
    /// One exited record's place in the order exits are let go: by exit time, then pid, then start time.
    struct ExitOrder: Sendable, Comparable {
        var time: Date
        var key: ProcessKey

        static func < (lhs: Self, rhs: Self) -> Bool {
            (lhs.time, lhs.key.pid, lhs.key.startMicroseconds) < (rhs.time, rhs.key.pid, rhs.key.startMicroseconds)
        }
    }

    /// What a resync has reported so far.
    struct Resync: Sendable, Equatable {
        /// The moment it describes: the end of the gap before it.
        var moment: Date
        var reported: [ProcessKey: ObservedProcess] = [:]
        var ended: [ProcessKey: ObservedProcess] = [:]
    }

    mutating func applyInResync(_ event: ProcessEvent) -> [ProcessKey] {
        switch event {
        case let .appeared(process):
            resync?.reported[process.key] = process
        case let .exited(process):
            resync?.ended[process.key] = process
        case let .gap(gap) where gap.reason.startsResync:
            let released = beginMoment(of: event)
            advance(to: gap.to)
            resync = Resync(moment: gap.to)
            return released
        case .resynchronized:
            return finishResync()
        case .changed, .gap, .firstPassEnded:
            // Not part of a resync (the contract allows none of them); the table waits for the marker.
            break
        }
        return []
    }

    /// Applies a resync whole: what it reported is running, what it ended has exited, and what it left out exited
    /// inside its gap.
    mutating func finishResync() -> [ProcessKey] {
        guard let finishing = resync else { return [] }
        resync = nil
        let running = records.values.filter { $0.exit == nil }.map(\.key)
        for key in running where finishing.reported[key] == nil && finishing.ended[key] == nil {
            guard var record = records[key] else { continue }
            record.exit = ProcessExit(time: finishing.moment, isExact: false)
            keepExited(record)
        }
        for process in finishing.reported.values {
            keepRunning(process)
        }
        for process in finishing.ended.values {
            keepExited(process)
        }
        return pruneAtLimit()
    }

    /// Keeps a running process's record, unless the table holds its exit.
    mutating func keepRunning(_ process: ObservedProcess) {
        guard process.exit == nil else {
            keepExited(process)
            return
        }
        if let existing = records[process.key], existing.exit != nil {
            return
        }
        replace(with: process)
    }

    /// Keeps a process's final record, unless the table holds its exit already.
    mutating func keepExited(_ process: ObservedProcess) {
        guard let exit = process.exit else {
            keepRunning(process)
            return
        }
        if let existing = records[process.key], existing.exit != nil {
            return
        }
        replace(with: process)
        recentExits.insertSorted(ExitOrder(time: exit.time, key: process.key))
    }

    /// Puts a record in place of the one with its key, keeping count of the parents records name, and what the process
    /// left by it.
    mutating func replace(with process: ObservedProcess) {
        let key = process.key
        if let previous = records[key] {
            unname(parent: previous.parent, of: key)
            var past = past(of: key)
            past.note(previous, replacedBy: process)
            pasts[key] = past == .nothingLeft ? nil : past
        }
        records[key] = process
        if case let .known(parent) = process.parent, parent != key {
            name(parent)
        }
    }

    /// Counts one more record naming `parent`, in the table or kept by its owner outside it.
    mutating func name(_ parent: ProcessKey) {
        namedAsParent[parent, default: 0] += 1
        unnamedHeld.remove(parent)
    }

    /// Counts one fewer record naming `parent`, and returns whether none names it now. `key` is the record's own, or
    /// `nil` for a record outside the table. A parent held past its time that nothing names now is noted, to be let go
    /// when the next moment begins or at the owner's next hold.
    @discardableResult
    mutating func unname(parent: Observed<ProcessKey>, of key: ProcessKey?) -> Bool {
        guard case let .known(parent) = parent, parent != key, let named = namedAsParent[parent] else { return false }
        if named > 1 {
            namedAsParent[parent] = named - 1
            return false
        }
        namedAsParent[parent] = nil
        if let exit = records[parent]?.exit, heldExits.containsSorted(ExitOrder(time: exit.time, key: parent)) {
            unnamedHeld.insert(parent)
        }
        return true
    }

    mutating func advance(to time: Date) {
        if latest.map({ time > $0 }) ?? true {
            latest = time
        }
    }

    /// If the event begins a moment later than any before, lets go of what nothing names and is past its time at that
    /// moment: the held exits left with nothing naming them, then the exits whose `keptAfterExit` is up. An exit past
    /// its time that a record names is held until nothing does.
    mutating func beginMoment(of event: ProcessEvent) -> [ProcessKey] {
        guard let moment = Self.moment(of: event), latest.map({ moment > $0 }) ?? true else { return [] }
        var released: [ProcessKey] = []
        letGoUnnamedHeld(into: &released)
        let kept = keptAfterExit.timeInterval
        while let oldest = recentExits.first, oldest.time.addingTimeInterval(kept) <= moment {
            recentExits.removeFirst()
            if namedAsParent[oldest.key] == nil {
                letGo(oldest.key, into: &released)
            } else {
                heldExits.insertSorted(oldest)
            }
        }
        return released
    }

    /// Lets go of every exit held past its time that nothing names now, and of each parent it leaves the same way.
    mutating func letGoUnnamedHeld(into released: inout [ProcessKey]) {
        guard !unnamedHeld.isEmpty else { return }
        let unnamed = unnamedHeld.sorted { ($0.pid, $0.startMicroseconds) < ($1.pid, $1.startMicroseconds) }
        for key in unnamed where unnamedHeld.contains(key) {
            letGo(key, into: &released)
        }
    }

    /// Lets go of the oldest exits while the table holds more than `exitedLimit`, and counts them. A parent held past
    /// its time that a drop leaves with nothing naming it stays until the next moment begins.
    mutating func pruneAtLimit() -> [ProcessKey] {
        var released: [ProcessKey] = []
        while exitedCount > exitedLimit {
            let first: ExitOrder? = switch (heldExits.first, recentExits.first) {
            case let (held?, recent?): min(held, recent)
            case let (held, recent): held ?? recent
            }
            guard let first else { break }
            exitsDroppedAtLimit += 1
            letGo(first.key, into: &released, parentsNow: false)
        }
        return released
    }

    /// Lets go of an exited record. A parent held past its time that it leaves with nothing naming it is let go next,
    /// and so on up, unless `parentsNow` is false: then it is left for the next moment.
    mutating func letGo(_ key: ProcessKey, into released: inout [ProcessKey], parentsNow: Bool = true) {
        var next: ProcessKey? = key
        while let current = next, let record = records.removeValue(forKey: current) {
            next = nil
            pasts[current] = nil
            released.append(current)
            unnamedHeld.remove(current)
            if let exit = record.exit {
                let order = ExitOrder(time: exit.time, key: current)
                recentExits.removeSorted(order)
                heldExits.removeSorted(order)
            }
            let leftUnnamed = unname(parent: record.parent, of: current)
            if parentsNow, leftUnnamed, case let .known(parent) = record.parent, unnamedHeld.contains(parent) {
                next = parent
            }
        }
    }
}
