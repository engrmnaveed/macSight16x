// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Checks a process stream, one event at a time, against the contract every `ProcessProvider` keeps.
///
/// Pure: it reads only the events it is given, the capabilities of the provider that sent them and the account
/// the person's processes run as. Every provider's tests run its streams through it. It keeps the record of
/// every process the stream has reported, so it is meant for tests and measurements, not for a stream that runs
/// for days.
public struct ProcessStreamAudit: Sendable {
    /// One rule of the stream contract (`ProcessProvider`, `docs/engineering/architecture.md` §16.2).
    public enum Rule: String, Sendable, Hashable, CaseIterable {
        /// A change or an exit for a process the stream has not reported as appeared.
        case notAppeared
        /// An event for a process after the stream reported its exit, or after falling behind left it out.
        case afterExit
        /// A second `appeared` for a running process, outside the run that follows a `fellBehind` gap.
        case appearedTwice
        /// An `exited` whose record has no exit, or an `appeared` or `changed` whose record has one.
        case exitMismatch
        /// A record first seen after it was last seen, or last seen after it exited.
        case timesOutOfOrder
        /// A record last seen earlier than the stream already reported for the same process.
        case lastSeenWentBack
        /// A fact the process keeps from its first report changed: `firstSeen`, `source` or `parent`.
        case firstSightChanged
        /// A `changed` that changes nothing but `lastSeen`.
        case heartbeat
        /// A record that names another provider, or claims more than the provider's capabilities allow.
        case contradictsCapabilities
        /// A process that appeared on a pid another running process still holds.
        case pidInUse
        /// Within one look, an event for a process that comes after an event for one of its descendants.
        case descendantFirst
        /// A gap that starts before an earlier gap ended.
        case gapsOverlap
        /// A gap that comes after the stream reported a moment later than the gap's start.
        case gapSentLate
        /// An event after a gap that reports a moment before the gap ended.
        case observedBeforeGapEnded
    }

    /// One event that breaks one rule.
    public struct Violation: Sendable, Hashable {
        /// The event's position in the stream, counted from zero.
        public let index: Int
        /// The rule it breaks.
        public let rule: Rule
        /// The process the event reports, or `nil` for a gap.
        public let process: ProcessKey?
    }

    /// Every violation found so far, in stream order.
    public private(set) var violations: [Violation] = []

    private let capabilities: ProcessCapabilities
    private let personUserID: UInt32
    /// The latest record of every process the stream has reported, running or not, for walking up parents.
    private var records: [ProcessKey: ObservedProcess] = [:]
    private var running: Set<ProcessKey> = []
    private var holderOfPID: [Int32: ProcessKey] = [:]
    /// Every process the stream has ended, or left out after falling behind.
    private var gone: Set<ProcessKey> = []
    /// After a `fellBehind` gap, the processes running before it that have not been reported again yet.
    private var resync: Set<ProcessKey>?
    /// The moment the current look reports, and the ancestors of every process reported in it so far.
    private var lookTime: Date?
    private var lookAncestors: Set<ProcessKey> = []
    private var latestObserved: Date?
    private var latestGapEnd: Date?
    private var index = 0

    /// Makes an audit of a stream from the provider these capabilities describe. A process counts as the person's
    /// when its owner is known to be `personUserID`.
    public init(capabilities: ProcessCapabilities, personUserID: UInt32) {
        self.capabilities = capabilities
        self.personUserID = personUserID
    }

    /// Every violation in a recorded stream, in stream order.
    public static func violations(
        in events: some Sequence<ProcessEvent>,
        capabilities: ProcessCapabilities,
        personUserID: UInt32
    ) -> [Violation] {
        var audit = ProcessStreamAudit(capabilities: capabilities, personUserID: personUserID)
        for event in events {
            audit.check(event)
        }
        return audit.violations
    }

    /// Checks the stream's next event, and adds what it breaks to `violations`.
    public mutating func check(_ event: ProcessEvent) {
        switch event {
        case let .appeared(process):
            appeared(process)
        case let .changed(process):
            endResync()
            changed(process)
        case let .exited(process):
            endResync()
            exited(process)
        case let .gap(gap):
            endResync()
            checkGap(gap)
        }
        index += 1
    }
}

private extension ProcessStreamAudit {
    mutating func appeared(_ process: ObservedProcess) {
        let key = process.key
        checkRecord(process, isFinal: false)
        if gone.contains(key) {
            report(.afterExit, key)
            return
        }
        if running.contains(key), let previous = records[key] {
            // Right after falling behind, a running process is reported again and reads as a change.
            if resync?.remove(key) == nil {
                report(.appearedTwice, key)
            }
            checkSameProcess(previous, process)
        } else {
            claimPID(of: key)
        }
        running.insert(key)
        records[key] = process
    }

    mutating func changed(_ process: ObservedProcess) {
        checkRecord(process, isFinal: false)
        guard let previous = runningRecord(process.key) else { return }
        checkSameProcess(previous, process)
        var unchanged = previous
        unchanged.lastSeen = process.lastSeen
        if unchanged == process {
            report(.heartbeat, process.key)
        }
        records[process.key] = process
    }

    mutating func exited(_ process: ObservedProcess) {
        checkRecord(process, isFinal: true)
        if let previous = runningRecord(process.key) {
            checkSameProcess(previous, process)
        }
        records[process.key] = process
        close(process.key)
    }

    /// The record of a running process, or `nil` after reporting why there is none.
    mutating func runningRecord(_ key: ProcessKey) -> ObservedProcess? {
        if running.contains(key), let record = records[key] {
            return record
        }
        report(gone.contains(key) ? .afterExit : .notAppeared, key)
        return nil
    }

    /// Gives a pid to a process that appeared. One still running that was not reported again after falling behind
    /// exited inside the gap; any other is still running.
    mutating func claimPID(of key: ProcessKey) {
        if let holder = holderOfPID[key.pid], holder != key {
            if resync?.remove(holder) != nil {
                close(holder)
            } else {
                report(.pidInUse, key)
            }
        }
        holderOfPID[key.pid] = key
    }

    mutating func close(_ key: ProcessKey) {
        running.remove(key)
        gone.insert(key)
        if holderOfPID[key.pid] == key {
            holderOfPID[key.pid] = nil
        }
    }

    /// The rules one record keeps on its own: its shape, its times, its place in the look and its provider's
    /// capabilities.
    mutating func checkRecord(_ process: ObservedProcess, isFinal: Bool) {
        let key = process.key
        let time = isFinal ? process.exit?.time ?? process.lastSeen : process.lastSeen
        observe(time, key)
        checkLook(time, process)
        if (process.exit != nil) != isFinal {
            report(.exitMismatch, key)
        }
        let lastAfterExit = process.exit.map { process.lastSeen > $0.time } ?? false
        if process.firstSeen > process.lastSeen || lastAfterExit {
            report(.timesOutOfOrder, key)
        }
        let ownedByPerson = process.ownerUserID == .known(personUserID)
        if process.source != capabilities.provider
            || !capabilities.contradictions(in: process, ownedByPerson: ownedByPerson).isEmpty
        {
            report(.contradictsCapabilities, key)
        }
    }

    /// The rules a record keeps against the record reported before it for the same process.
    mutating func checkSameProcess(_ previous: ObservedProcess, _ process: ObservedProcess) {
        if process.lastSeen < previous.lastSeen {
            report(.lastSeenWentBack, process.key)
        }
        if process.firstSeen != previous.firstSeen || process.source != previous.source
            || process.parent != previous.parent
        {
            report(.firstSightChanged, process.key)
        }
    }

    /// Events that report the same moment, with no gap between them, are one look. Within it, a process must come
    /// before its descendants: it must not be an ancestor of a process the look already reported.
    mutating func checkLook(_ time: Date, _ process: ObservedProcess) {
        if lookTime != time {
            lookTime = time
            lookAncestors = []
        }
        if lookAncestors.contains(process.key) {
            report(.descendantFirst, process.key)
        }
        // Each ancestor is added once, and a walk stops at one already added, so a loop in bad records ends.
        var next = process.parent
        while case let .known(parent) = next, lookAncestors.insert(parent).inserted {
            next = records[parent]?.parent ?? .unknown(.notReported)
        }
    }

    /// Notes a moment the stream reports, which must not be before the end of a gap already sent.
    mutating func observe(_ time: Date, _ key: ProcessKey) {
        if let latestGapEnd, time < latestGapEnd {
            report(.observedBeforeGapEnded, key)
        }
        latestObserved = max(latestObserved ?? time, time)
    }

    mutating func checkGap(_ gap: ObservationGap) {
        if let latestObserved, latestObserved > gap.from {
            report(.gapSentLate, nil)
        }
        if let latestGapEnd, gap.from < latestGapEnd {
            report(.gapsOverlap, nil)
        }
        latestGapEnd = max(latestGapEnd ?? gap.to, gap.to)
        lookTime = nil
        lookAncestors = []
        if gap.reason == .fellBehind {
            resync = running
        }
    }

    /// Ends the run of `appeared` that follows a `fellBehind` gap. A process it did not report again exited inside
    /// the gap.
    mutating func endResync() {
        guard let pending = resync else { return }
        for key in pending {
            close(key)
        }
        resync = nil
    }

    mutating func report(_ rule: Rule, _ process: ProcessKey?) {
        violations.append(Violation(index: index, rule: rule, process: process))
    }
}
