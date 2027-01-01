// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Decides when each source is read, and how each read follows the source's previous one. Pure, so it can be
/// tested with exact times.
///
/// Times are durations since the sampler started. A slot is a time, in whole seconds since then, that is a whole
/// number of a source's intervals. Every read is on a slot, every slot is read at most once, and a source's next slot
/// after a change of interval is the first slot of the new interval after its last read and not before the change
/// (docs/engineering/architecture.md §6.3).
///
/// A source can also ask for one read outside its slots, when something it watches has changed: an extra read, at a
/// whole second, never in a second in which the source was already read and never while a read of it is running.
/// Its own slots stay where they were.
struct SamplingSchedule: Sendable {
    /// What to do for one source at one wakeup.
    enum Step: Sendable, Equatable {
        /// Read the source for this slot.
        case read(MetricSourceID, slot: Int64)
        /// Read the source once outside its slots, as it asked. If the read fails, the gap runs from `from`, the
        /// whole second of the read, to `until`, the source's next slot.
        case extraRead(MetricSourceID, from: Int64, until: Int64)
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
        /// The whole second at which an extra read is due, or `nil` when none was asked for.
        var extra: Int64?
        /// The whole second in which the last read began, on a slot or extra.
        var lastReadSecond: Int64?

        /// The interval in force, in whole seconds, or `nil` when the source is not read now.
        var interval: Int64? {
            isActive ? rule.intervalSeconds(isWatched: isWatched) : nil
        }

        /// Notes that a read began. It looks after every extra read asked for until now, so none is still due.
        mutating func began(at now: Duration) {
            readStart = now
            breaksAtReadStart = breaks
            lastReadSecond = now.components.seconds
            extra = nil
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
        if entry.interval == nil {
            entry.extra = nil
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

    /// Stops reading a source, watched or not, until it is next set to be read.
    mutating func deactivate(_ source: MetricSourceID, at now: Duration) {
        guard let entry = entries[source] else { return }
        set(source, rule: entry.rule, isActive: false, isWatched: entry.isWatched, at: now)
    }

    /// Whether the source has been set in this schedule, read now or not.
    func isKnown(_ source: MetricSourceID) -> Bool {
        entries[source] != nil
    }

    /// Whether a source is read on some interval now.
    func isScheduled(_ source: MetricSourceID) -> Bool {
        entries[source]?.interval != nil
    }

    /// The interval a source is read on now, in whole seconds, or `nil` when it is not read now.
    func interval(of source: MetricSourceID) -> Int64? {
        entries[source]?.interval
    }

    /// The next whole second at which anything is due, a slot or an extra read, or `nil` when no source is read now.
    func nextWake() -> Int64? {
        var earliest: Int64?
        for entry in entries.values {
            guard let interval = entry.interval else { continue }
            var due = entry.firstDue(every: interval)
            if let extra = entry.extra, entry.readStart == nil {
                due = min(due, extra)
            }
            earliest = min(earliest ?? due, due)
        }
        return earliest
    }

    /// Asks for one read of a source outside its slots, at the whole second `second`, or at the first whole second
    /// after the one in which it was last read if that is later: a source is read at most once in any second. Asked
    /// for again before it is made, the earlier second stands. A read that begins on a slot, at or after the second
    /// the extra read was asked for, counts as the extra read too. Returns `false`, and nothing is asked, when the
    /// source is not read now.
    @discardableResult
    mutating func readSoon(_ source: MetricSourceID, from second: Int64) -> Bool {
        guard var entry = entries[source], entry.interval != nil else { return false }
        let due = max(second, (entry.lastReadSecond ?? -1) + 1)
        entry.extra = min(entry.extra ?? due, due)
        entries[source] = entry
        return true
    }

    /// What to do now, in the order the sources were added. Each read must be followed by `finishedReading`.
    mutating func steps(at now: Duration, waking: Bool = false) -> [Step] {
        var steps: [Step] = []
        for source in order {
            guard var entry = entries[source], let interval = entry.interval else { continue }
            if waking {
                // Break every rate. Count the slots of interrupted reads before any answer can free a source.
                entry.breaks += 1
                entries[source] = entry
            }
            let due = entry.firstDue(every: interval)
            guard Duration.seconds(due) <= now else {
                if !waking, let extra = entry.extra, Duration.seconds(extra) <= now, entry.readStart == nil {
                    steps.append(.extraRead(source, from: now.components.seconds, until: due))
                    entry.began(at: now)
                    entries[source] = entry
                }
                continue
            }
            let current = Self.slot(atOrBefore: now, every: interval)
            if entry.readStart != nil {
                steps.append(.missed(source, from: due, until: current + interval, reason: .fellBehind))
                entry.breaks += 1
            } else {
                if current > due, entry.lastSlot != nil {
                    steps.append(.missed(source, from: due, until: current, reason: .notRunning))
                    entry.breaks += 1
                }
                if waking {
                    // Leave the current slot for the ordinary pass, possibly at a new pace.
                    entry.notBefore = max(entry.notBefore, .seconds(current))
                    entries[source] = entry
                    continue
                }
                steps.append(.read(source, slot: current))
                entry.began(at: now)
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

    /// Records that a source's read has ended, at `now`, and whether it returned readings, so it can be read again.
    /// An extra read asked for while it ran may have been asked for after it looked, so it is made at the first
    /// whole second after the read ended.
    mutating func finishedReading(_ source: MetricSourceID, succeeded: Bool, at now: Duration? = nil) {
        guard var entry = entries[source], let start = entry.readStart else { return }
        if succeeded {
            entry.previousRead = (start, entry.breaksAtReadStart)
        } else {
            entry.breaks += 1
        }
        entry.readStart = nil
        if let extra = entry.extra, let now, extra <= now.components.seconds {
            entry.extra = now.components.seconds + 1
        }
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
