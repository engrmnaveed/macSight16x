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
///   a parent, held by its owner, or still within `keptAfterExit`, and counts it in `exitsDroppedAtLimit`.
///
/// Each event it applies returns the keys it let go of: nothing can ask about those processes after that, so their
/// owner forgets them (`AttributionMemory.forget`). The sampling provider and the sessions (M2-06) share this type.
public struct ProcessTableState: ProcessTable, Sendable, Equatable {
    /// How many exited records a table keeps unless told otherwise.
    ///
    /// A bound, so that a burst of short-lived processes (a build that starts thousands of compilers) cannot grow the
    /// table without limit. An attribution memory that is to drop nothing still asked about needs room for the
    /// system's limit on processes plus this many (actors-and-agents §2, Memory).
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
    /// How many records name each key as their parent: those the table holds, and those its owner keeps outside it.
    private var namedAsParent: [ProcessKey: Int] = [:]
    /// The processes the owner said it still needs, as it last said.
    private var heldByOwner: Set<ProcessKey> = []
    /// Exited records still within `keptAfterExit`, oldest exit first.
    private var recentExits: [ExitOrder] = []
    /// Exited records past `keptAfterExit` that a record names as its parent, oldest exit first.
    private var heldExits: [ExitOrder] = []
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
    /// - `appeared` and `changed` keep the record as the process stands; `exited` keeps its final record.
    /// - A gap moves the table's time to the gap's end. A gap with the reason `subscriberFellBehind` starts a resync,
    ///   and voids one under way: the table holds the resync's records until its marker, then applies them whole.
    ///   A process it held as running that the resync neither reported again nor ended exited inside the gap: the
    ///   table gives it an exit at the gap's end, not exact, the moment the stream told it so.
    /// - Nothing reported for a process after its exit brings it back while the table keeps its final record.
    @discardableResult
    mutating func apply(_ event: ProcessEvent) -> [ProcessKey] {
        if resync != nil {
            return applyInResync(event)
        }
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
        case .resynchronized:
            return []
        }
        return prune()
    }

    /// Keeps the exited records of these processes, which the table's owner still needs, as if a record it keeps named
    /// each of them, and returns the keys it let go of because the owner no longer needs them.
    ///
    /// The sampling provider keeps two kinds this way: the parents of the processes waiting over its open-record
    /// limit, which are not in the stream yet but whose chain must stay whole until they are; and processes reported
    /// as exited that are still read alive, whose children must still find them. Each call replaces the keys given
    /// before. A key the table no longer holds is not brought back.
    @discardableResult
    mutating func hold(_ keys: some Sequence<ProcessKey>) -> [ProcessKey] {
        let held = Set(keys)
        for added in held.subtracting(heldByOwner) {
            namedAsParent[added, default: 0] += 1
        }
        var released: [ProcessKey] = []
        let removed = heldByOwner.subtracting(held)
        heldByOwner = held
        for key in removed.sorted(by: { ($0.pid, $0.startMicroseconds) < ($1.pid, $1.startMicroseconds) }) {
            if unname(parent: .known(key), of: nil), let exit = records[key]?.exit,
               contains(ExitOrder(time: exit.time, key: key), in: heldExits)
            {
                letGo(key, into: &released)
            }
        }
        return released + prune()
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
            advance(to: gap.to)
            resync = Resync(moment: gap.to)
        case .resynchronized:
            return finishResync()
        case .changed, .gap:
            // Not part of a resync (the contract allows neither); the table waits for the marker.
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
        return prune()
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
        insert(ExitOrder(time: exit.time, key: process.key), into: &recentExits)
    }

    /// Puts a record in place of the one with its key, keeping count of the parents records name.
    mutating func replace(with process: ObservedProcess) {
        let key = process.key
        if let previous = records[key] {
            unname(parent: previous.parent, of: key)
        }
        records[key] = process
        if case let .known(parent) = process.parent, parent != key {
            namedAsParent[parent, default: 0] += 1
        }
    }

    /// Counts one fewer record naming `parent`, and returns whether none names it now. `key` is the record's own, or
    /// `nil` for a record outside the table.
    @discardableResult
    mutating func unname(parent: Observed<ProcessKey>, of key: ProcessKey?) -> Bool {
        guard case let .known(parent) = parent, parent != key, let named = namedAsParent[parent] else { return false }
        if named > 1 {
            namedAsParent[parent] = named - 1
            return false
        }
        namedAsParent[parent] = nil
        return true
    }

    mutating func advance(to time: Date) {
        if latest.map({ time > $0 }) ?? true {
            latest = time
        }
    }

    /// Lets go of what the table no longer keeps: exits past `keptAfterExit` that nothing names as a parent, then
    /// the oldest exits while it holds more than `exitedLimit`.
    mutating func prune() -> [ProcessKey] {
        var released: [ProcessKey] = []
        if let latest {
            let kept = keptAfterExit.timeInterval
            while let oldest = recentExits.first, oldest.time.addingTimeInterval(kept) <= latest {
                recentExits.removeFirst()
                if namedAsParent[oldest.key] == nil {
                    letGo(oldest.key, into: &released)
                } else {
                    insert(oldest, into: &heldExits)
                }
            }
        }
        while exitedCount > exitedLimit {
            let first: ExitOrder? = switch (heldExits.first, recentExits.first) {
            case let (held?, recent?): min(held, recent)
            case let (held, recent): held ?? recent
            }
            guard let first else { break }
            exitsDroppedAtLimit += 1
            letGo(first.key, into: &released)
        }
        return released
    }

    /// Lets go of an exited record, and then of each parent above it that nothing names any more and that is past
    /// `keptAfterExit`.
    mutating func letGo(_ key: ProcessKey, into released: inout [ProcessKey]) {
        var next: ProcessKey? = key
        while let current = next, let record = records.removeValue(forKey: current) {
            next = nil
            released.append(current)
            if let exit = record.exit {
                let order = ExitOrder(time: exit.time, key: current)
                remove(order, from: &recentExits)
                remove(order, from: &heldExits)
            }
            if unname(parent: record.parent, of: current), case let .known(parent) = record.parent,
               let parentRecord = records[parent], let parentExit = parentRecord.exit,
               contains(ExitOrder(time: parentExit.time, key: parent), in: heldExits)
            {
                next = parent
            }
        }
    }

    func insert(_ order: ExitOrder, into list: inout [ExitOrder]) {
        list.insert(order, at: position(of: order, in: list))
    }

    func remove(_ order: ExitOrder, from list: inout [ExitOrder]) {
        let index = position(of: order, in: list)
        if index < list.count, list[index].key == order.key {
            list.remove(at: index)
        }
    }

    func contains(_ order: ExitOrder, in list: [ExitOrder]) -> Bool {
        let index = position(of: order, in: list)
        return index < list.count && list[index].key == order.key
    }

    /// The first place in a sorted list whose entry is not before `order`.
    func position(of order: ExitOrder, in list: [ExitOrder]) -> Int {
        var low = 0
        var high = list.count
        while low < high {
            let middle = (low + high) / 2
            if list[middle] < order {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low
    }
}

private extension Duration {
    /// The duration in seconds, as a time interval.
    var timeInterval: TimeInterval {
        let parts = components
        return TimeInterval(parts.seconds) + TimeInterval(parts.attoseconds) / 1e18
    }
}
