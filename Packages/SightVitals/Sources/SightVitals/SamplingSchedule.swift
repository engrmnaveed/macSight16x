// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Decides when each source is read. Pure, so it can be tested with exact times.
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
        /// These slots of the source passed without a read, and why.
        case missed(MetricSourceID, from: Int64, to: Int64, reason: GapReason)
    }

    private struct Entry: Sendable {
        var rule: SamplingRule
        var isActive: Bool
        var isWatched: Bool
        /// The last slot handled, read or missed. Nothing before or on it is read again.
        var lastSlot: Int64?
        /// When the interval last changed. No slot before it is read or counted as missed.
        var notBefore: Duration
        var isReading = false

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
    mutating func set(
        _ source: MetricSourceID,
        rule: SamplingRule,
        isActive: Bool,
        isWatched: Bool,
        at now: Duration
    ) {
        guard var entry = entries[source] else {
            entries[source] = Entry(rule: rule, isActive: isActive, isWatched: isWatched, lastSlot: nil, notBefore: now)
            order.append(source)
            return
        }
        let before = entry.interval
        entry.rule = rule
        entry.isActive = isActive
        entry.isWatched = isWatched
        if entry.interval != before {
            entry.notBefore = now
        }
        entries[source] = entry
    }

    /// Marks which sources someone is looking at, from `now`.
    mutating func setWatched(_ watched: Set<MetricSourceID>, at now: Duration) {
        for source in order {
            guard let entry = entries[source] else { continue }
            set(
                source,
                rule: entry.rule,
                isActive: entry.isActive,
                isWatched: watched.contains(source),
                at: now
            )
        }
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
            if entry.isReading {
                steps.append(.missed(source, from: due, to: current, reason: .fellBehind))
            } else {
                if current > due, entry.lastSlot != nil {
                    steps.append(.missed(source, from: due, to: current - interval, reason: .notRunning))
                }
                steps.append(.read(source, slot: current))
                entry.isReading = true
            }
            entry.lastSlot = current
            entries[source] = entry
        }
        return steps
    }

    /// Records that a source's read has ended, so it can be read again.
    mutating func finishedReading(_ source: MetricSourceID) {
        entries[source]?.isReading = false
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
