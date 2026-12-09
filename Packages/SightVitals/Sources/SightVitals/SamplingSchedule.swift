// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Decides when each source is read, and how each read follows the source's previous one. Pure, so it can be
/// tested with exact times.
///
/// Times are durations since the sampler started. A slot is a time, in whole seconds since then, that is a whole
/// number of a source's intervals. Every read is on a slot, every slot is read at most once, and a source's next slot
/// after a change of interval is the first slot of the new interval after its last read and not before the change
/// (docs/engineering/architecture.md §6.3).
struct SamplingSchedule: Sendable {
    /// What to do for one source at one wakeup.
    enum Step: Sendable, Equatable {
        /// Read the source for this slot.
        case read(MetricSourceID, slot: Int64)
        /// The source's slots from `from` on passed without a read, and why. They end at `until`: the start of the
        /// slot after the last of them, at the interval in force. So one missed slot is one interval long.
        case missed(MetricSourceID, from: Int64, until: Int64, reason: GapReason)
    }

    /// How a read follows the source's previous successful read.
    struct Continuity: Sendable, Equatable {
        /// The time since the previous successful read began, or `nil` when there was none.
        let sincePrevious: Duration?
        /// Whether nothing came between the two reads.
        let isContinuous: Bool
    }

    private struct Entry: Sendable {
        var rule: SamplingRule
        var isActive: Bool
        var isWatched: Bool
        /// The last slot handled, read or missed. Nothing before or on it is read again.
        var lastSlot: Int64?
        /// When the interval last changed. No slot before it is read or counted as missed.
        var notBefore: Duration
        /// When the read in progress began, or `nil` when no read is in progress.
        var readStart: Duration?
        /// Everything that breaks the line between two reads, counted: a missed slot, a failed read, a time when the
        /// source was not read.
        var breaks = 0
        var breaksAtReadStart = 0
        /// When the last successful read began, and the count of breaks then.
        var previousRead: (start: Duration, breaks: Int)?

        /// The interval in force, in whole seconds, or `nil` when the source is not read now.
        var interval: Int64? {
            isActive ? rule.intervalSeconds(isWatched: isWatched) : nil
        }

        func firstDue(every interval: Int64) -> Int64 {
            let due = SamplingSchedule.slot(atOrAfter: notBefore, every: interval)
            guard let lastSlot, due <= lastSlot else { return due }
            return (lastSlot / interval + 1) * interval
        }
    }

    private var entries: [MetricSourceID: Entry] = [:]
    private var order: [MetricSourceID] = []

    /// Adds a source or changes how it is read. A change of interval takes effect from `now`.
    ///
    /// Returns whether the source stopped being read: it was read on some interval before and is not now.
    @discardableResult
    mutating func set(
        _ source: MetricSourceID,
        rule: SamplingRule,
        isActive: Bool,
        isWatched: Bool,
        at now: Duration
    ) -> Bool {
        guard var entry = entries[source] else {
            entries[source] = Entry(rule: rule, isActive: isActive, isWatched: isWatched, lastSlot: nil, notBefore: now)
            order.append(source)
            return false
        }
        let before = entry.interval
        entry.rule = rule
        entry.isActive = isActive
        entry.isWatched = isWatched
        if entry.interval != before {
            entry.notBefore = now
        }
        let stopped = before != nil && entry.interval == nil
        if stopped {
            entry.breaks += 1
        }
        entries[source] = entry
        return stopped
    }

    /// Marks which sources someone is looking at, from `now`. Returns the sources that stopped being read.
    @discardableResult
    mutating func setWatched(_ watched: Set<MetricSourceID>, at now: Duration) -> [MetricSourceID] {
        var stopped: [MetricSourceID] = []
        for source in order {
            guard let entry = entries[source] else { continue }
            let isWatched = watched.contains(source)
            if set(source, rule: entry.rule, isActive: entry.isActive, isWatched: isWatched, at: now) {
                stopped.append(source)
            }
        }
        return stopped
    }

    /// Whether a source is read on some interval now.
    func isScheduled(_ source: MetricSourceID) -> Bool {
        entries[source]?.interval != nil
    }

    /// The interval a source is read on now, in whole seconds, or `nil` when it is not read now.
    func interval(of source: MetricSourceID) -> Int64? {
        entries[source]?.interval
    }

    /// The next slot at which anything is due, or `nil` when no source is read now.
    func nextWake() -> Int64? {
        var earliest: Int64?
        for entry in entries.values {
            guard let interval = entry.interval else { continue }
            let due = entry.firstDue(every: interval)
            earliest = min(earliest ?? due, due)
        }
        return earliest
    }

    /// What to do now, in the order the sources were added. Each read must be followed by `finishedReading`.
    mutating func steps(at now: Duration) -> [Step] {
        var steps: [Step] = []
        for source in order {
            guard var entry = entries[source], let interval = entry.interval else { continue }
            let due = entry.firstDue(every: interval)
            guard Duration.seconds(due) <= now else { continue }
            let current = Self.slot(atOrBefore: now, every: interval)
            if entry.readStart != nil {
                steps.append(.missed(source, from: due, until: current + interval, reason: .fellBehind))
                entry.breaks += 1
            } else {
                if current > due, entry.lastSlot != nil {
                    steps.append(.missed(source, from: due, until: current, reason: .notRunning))
                    entry.breaks += 1
                }
                steps.append(.read(source, slot: current))
                entry.readStart = now
                entry.breaksAtReadStart = entry.breaks
            }
            entry.lastSlot = current
            entries[source] = entry
        }
        return steps
    }

    /// How the read in progress follows the source's previous successful read, or `nil` when no read is in progress.
    func continuity(of source: MetricSourceID) -> Continuity? {
        guard let entry = entries[source], let start = entry.readStart else { return nil }
        guard let previous = entry.previousRead else {
            return Continuity(sincePrevious: nil, isContinuous: false)
        }
        return Continuity(sincePrevious: start - previous.start, isContinuous: previous.breaks == entry.breaks)
    }

    /// Records that a source's read has ended, and whether it returned readings, so it can be read again.
    mutating func finishedReading(_ source: MetricSourceID, succeeded: Bool) {
        guard var entry = entries[source], let start = entry.readStart else { return }
        if succeeded {
            entry.previousRead = (start, entry.breaksAtReadStart)
        } else {
            entry.breaks += 1
        }
        entry.readStart = nil
        entries[source] = entry
    }

    /// The first slot of an interval at or after a time.
    static func slot(atOrAfter time: Duration, every interval: Int64) -> Int64 {
        guard time > .zero else { return 0 }
        let (seconds, attoseconds) = time.components
        let whole = attoseconds > 0 ? seconds + 1 : seconds
        return (whole + interval - 1) / interval * interval
    }

    /// The last slot of an interval at or before a time.
    static func slot(atOrBefore time: Duration, every interval: Int64) -> Int64 {
        guard time > .zero else { return 0 }
        return time.components.seconds / interval * interval
    }
}
