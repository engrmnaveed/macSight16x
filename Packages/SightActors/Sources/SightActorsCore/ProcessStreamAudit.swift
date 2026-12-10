// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Checks a process stream, one event at a time, against the contract every `ProcessProvider` keeps.
///
/// Pure: it reads only the events it is given, the capabilities of the provider that sent them and the account
/// the person's processes run as. Every provider's tests run its streams through it. It keeps the record of every
/// process the stream has reported, so it is meant for tests and measurements, not for a stream that runs for days.
///
/// A stream starts inside its opening, which like a resync is a run that ends with the `resynchronized` marker. Inside
/// a run the time rule does not apply, ancestry is checked across all of it whatever the moments, and what follows the
/// marker is held to the latest moment the run carried.
public struct ProcessStreamAudit: Sendable {
    /// One rule of the stream contract (`ProcessProvider`, `docs/engineering/architecture.md` §16.2).
    public enum Rule: Sendable, Hashable {
        /// A change or an exit for a process the stream has not reported, or, in a resync, an exit for one the
        /// subscriber did not hold.
        case notAppeared
        /// An event for a process after the stream reported its exit, or after a resync left it out.
        case afterExit
        /// A second `appeared` for a running process, other than its one report in a resync.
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
        /// Within one look of a provider with an interval, or within a run (the opening or a resync) whatever its
        /// moments, an event for a process after
        /// one for a process it is an ancestor of.
        case descendantFirst
        /// Outside a run (the opening or a resync), a moment earlier than one the stream already reported, a gap's
        /// start and end included, or the latest moment a run carried.
        case timeWentBack(TimeCause)
        /// More running processes than `ProviderStream.openRecordLimit`.
        case tooManyRunning
        /// A run, the opening or a resync, not as the contract has it.
        case brokenResync(ResyncCause)
    }

    /// One event that breaks one rule.
    public struct Violation: Sendable, Hashable {
        /// The event's position in the stream, counted from zero.
        public let index: Int
        /// The rule it breaks.
        public let rule: Rule
        /// The process the event reports, or `nil` for a gap or a marker.
        public let process: ProcessKey?
    }

    /// A run under way, the stream's opening or a resync: what it has reported so far, against what the subscriber
    /// held before it.
    private struct Resync: Sendable {
        /// The moment a resync describes, the end of the gap before it, which no record in it may report a moment
        /// after; `nil` for the opening, which has no such bound.
        let moment: Date?
        /// The latest moment the run has carried: what follows its marker is no earlier.
        var latest: Date?
        var reported: [ProcessKey: ObservedProcess] = [:]
        var ended: [ProcessKey: ObservedProcess] = [:]
        var holderOfPID: [Int32: ProcessKey] = [:]
        var count = 0
    }

    /// The events checked against each other for the order of ancestors: one look, or one run (the opening or a
    /// resync), whatever the moments in it.
    private struct Look: Sendable {
        /// The look's moment, or `nil` for a run.
        var time: Date?
        /// The ancestors of every process the look has reported, but the last.
        var ancestors: Set<ProcessKey> = []
        /// The last process the look reported. Its ancestors are added only if another event follows, so a look of
        /// one event walks nothing.
        var last: ObservedProcess?
    }

    /// Every violation found so far, in stream order.
    public private(set) var violations: [Violation] = []

    private let capabilities: ProcessCapabilities
    private let personUserID: UInt32
    /// The latest record of every process the stream has reported, running or not, for walking up parents.
    private var records: [ProcessKey: ObservedProcess] = [:]
    private var running: Set<ProcessKey> = []
    private var holderOfPID: [Int32: ProcessKey] = [:]
    /// Every process the stream has ended, or a resync left out.
    private var gone: Set<ProcessKey> = []
    /// The run under way. A stream starts inside its opening, a run from nothing, until the marker.
    private var resync: Resync? = Resync(moment: nil)
    private var look = Look()
    /// The latest moment the stream reported outside a run, gap ends and the latest moment a run carried included, and
    /// whether it was a gap's end.
    private var latest: Date?
    private var latestIsGapEnd = false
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
        if resync == nil {
            checkInStream(event)
        } else {
            checkInResync(event)
        }
        index += 1
    }
}

private extension ProcessStreamAudit {
    mutating func checkInStream(_ event: ProcessEvent) {
        switch event {
        case let .appeared(process): appeared(process)
        case let .changed(process): changed(process)
        case let .exited(process): exited(process)
        case let .gap(gap): checkGap(gap)
        case .resynchronized: report(.brokenResync(.markerWithoutResync), nil)
        }
    }

    /// Inside a run only reports, exits of what the subscriber held, a new fall behind and the marker belong.
    mutating func checkInResync(_ event: ProcessEvent) {
        switch event {
        case let .appeared(process): reportedAgain(process)
        case let .exited(process): exitedInResync(process)
        case let .gap(gap) where gap.reason.startsResync: checkGap(gap)
        case .resynchronized: finishResync()
        case let .changed(process): report(.brokenResync(.changeInResync), process.key)
        case .gap: report(.brokenResync(.otherGapInResync), nil)
        }
    }

    mutating func appeared(_ process: ObservedProcess) {
        let key = process.key
        checkRecord(process, isFinal: false)
        observe(process.lastSeen, process)
        if gone.contains(key) {
            report(.afterExit, key)
            return
        }
        if running.contains(key), let previous = records[key] {
            report(.appearedTwice, key)
            checkSameProcess(previous, process)
        } else {
            if let holder = holderOfPID[key.pid], holder != key {
                report(.pidInUse, key)
            }
            holderOfPID[key.pid] = key
            running.insert(key)
        }
        records[key] = process
        if running.count > ProviderStream.openRecordLimit {
            report(.tooManyRunning, key)
        }
    }

    mutating func changed(_ process: ObservedProcess) {
        checkRecord(process, isFinal: false)
        observe(process.lastSeen, process)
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
        observe(process.exit?.time ?? process.lastSeen, process)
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

    mutating func close(_ key: ProcessKey) {
        running.remove(key)
        gone.insert(key)
        if holderOfPID[key.pid] == key {
            holderOfPID[key.pid] = nil
        }
    }

    /// The rules one record keeps on its own: its shape, its times and its provider's capabilities.
    mutating func checkRecord(_ process: ObservedProcess, isFinal: Bool) {
        let key = process.key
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

    /// Notes a moment the stream reports outside a run, which must not be before one it reported already. For a
    /// provider with an interval, the moment also places the event in its look.
    mutating func observe(_ time: Date, _ process: ObservedProcess) {
        if let latest, time < latest {
            report(.timeWentBack(latestIsGapEnd ? .eventBeforeGapEnd : .eventBeforeEarlierEvent), process.key)
        }
        advance(to: time, isGapEnd: false)
        if capabilities.interval != nil {
            if look.time != time {
                look = Look(time: time)
            }
            checkAncestry(process)
        }
    }

    /// Keeps the latest moment reported, never moving it back.
    mutating func advance(to time: Date, isGapEnd: Bool) {
        if latest.map({ time > $0 }) ?? true {
            latest = time
            latestIsGapEnd = isGapEnd
        }
    }

    /// No process the look reported before this one may be a descendant of this one.
    mutating func checkAncestry(_ process: ObservedProcess) {
        if let last = look.last {
            var next = last.parent
            var links = 0
            // A walk stops at a key already added, so a loop in bad records ends.
            while case let .known(parent) = next, links < Self.ancestorLimit, look.ancestors.insert(parent).inserted {
                links += 1
                next = (resync?.reported[parent] ?? records[parent])?.parent ?? .unknown(.notReported)
            }
        }
        if look.ancestors.contains(process.key) {
            report(.descendantFirst, process.key)
        }
        look.last = process
    }

    /// A gap reports its start and then its end. One that starts a resync starts at the last moment the
    /// subscriber was given, and voids a resync under way.
    mutating func checkGap(_ gap: ObservationGap) {
        if let latest, gap.from < latest {
            report(.timeWentBack(.gapBeforeEarlierMoment), nil)
        } else if let latest, gap.from > latest, gap.reason.startsResync {
            report(.brokenResync(.gapNotAtLastMoment), nil)
        }
        advance(to: gap.to, isGapEnd: true)
        look = Look()
        if gap.reason.startsResync {
            resync = Resync(moment: gap.to)
        }
    }
}

private extension ProcessStreamAudit {
    /// A process reported again in a resync, as it stands at the resync's moment, or one that started in the
    /// lost span.
    mutating func reportedAgain(_ process: ObservedProcess) {
        let key = process.key
        checkRecord(process, isFinal: false)
        checkResyncRecord(process, at: process.lastSeen)
        if gone.contains(key) || resync?.ended[key] != nil {
            report(.afterExit, key)
            return
        }
        if resync?.reported[key] != nil {
            report(.appearedTwice, key)
            return
        }
        if running.contains(key), let previous = records[key] {
            checkSameProcess(previous, process)
        }
        if let holder = resync?.holderOfPID[key.pid], holder != key {
            report(.pidInUse, key)
        }
        resync?.holderOfPID[key.pid] = key
        resync?.reported[key] = process
    }

    /// The final record, in a resync, of a process the subscriber held that exited in the lost span.
    mutating func exitedInResync(_ process: ObservedProcess) {
        let key = process.key
        checkRecord(process, isFinal: true)
        checkResyncRecord(process, at: process.exit?.time ?? process.lastSeen)
        if gone.contains(key) || resync?.ended[key] != nil {
            report(.afterExit, key)
            return
        }
        if resync?.reported[key] != nil {
            report(.brokenResync(.openAndEnded), key)
            return
        }
        guard running.contains(key), let previous = records[key] else {
            report(.notAppeared, key)
            return
        }
        checkSameProcess(previous, process)
        resync?.ended[key] = process
    }

    /// A record in a run reports a moment no later than a resync's (the time rule does not apply otherwise inside a
    /// run), the run stays within one buffer, and it reports ancestors first, whatever their moments.
    mutating func checkResyncRecord(_ process: ObservedProcess, at time: Date) {
        guard var current = resync else { return }
        current.count += 1
        if let moment = current.moment, time > moment {
            report(.brokenResync(.momentAfterResync), process.key)
        }
        if current.latest.map({ time > $0 }) ?? true {
            current.latest = time
        }
        if current.count == ProviderStream.openRecordLimit + 1 {
            report(.brokenResync(.tooLarge), process.key)
        }
        resync = current
        checkAncestry(process)
    }

    /// The marker: what the run reported is running, what it ended has exited, and what a resync left out exited
    /// inside its gap. What follows reports no moment earlier than the latest the run carried.
    mutating func finishResync() {
        guard let finishing = resync else { return }
        if let carried = finishing.latest {
            advance(to: carried, isGapEnd: false)
        }
        for key in running where finishing.reported[key] == nil {
            close(key)
        }
        records.merge(finishing.ended) { _, final in final }
        for (key, process) in finishing.reported {
            records[key] = process
            running.insert(key)
            holderOfPID[key.pid] = key
        }
        resync = nil
        look = Look()
    }

    mutating func report(_ rule: Rule, _ process: ProcessKey?) {
        violations.append(Violation(index: index, rule: rule, process: process))
    }
}
