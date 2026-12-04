// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Turns two reads of the CPU's counters into readings. Pure: no system calls and no clock.
enum CPUUsage {
    /// The three names of one group of cores: the whole machine, one core, or one level.
    struct Names: Sendable {
        let usage: MetricName
        let user: MetricName
        let system: MetricName

        var all: [MetricName] {
            [usage, user, system]
        }

        static let machine = Names(
            usage: CPUMetric.usage,
            user: CPUMetric.user,
            system: CPUMetric.system
        )
        static let core = Names(
            usage: CPUMetric.coreUsage,
            user: CPUMetric.coreUser,
            system: CPUMetric.coreSystem
        )
        static let level = Names(
            usage: CPUMetric.levelUsage,
            user: CPUMetric.levelUser,
            system: CPUMetric.levelSystem
        )
    }

    /// The load average names, which every Mac gives.
    static let loadNames = [CPUMetric.loadOneMinute, CPUMetric.loadFiveMinutes, CPUMetric.loadFifteenMinutes]

    /// How far a core's ticks over one interval may stray from the median core's, in ticks, before it has no figure.
    /// With `strayShare`, about 2.5 times the widest gap measured at five seconds and three at one second
    /// (docs/engineering/vitals/cpu.md §3).
    static let strayTicks = 8.0

    /// How far a core's ticks may stray from the median core's, as a share of the median, on top of `strayTicks`.
    static let strayShare = 0.02

    /// Readings for one read: the shares of time since the previous read for the whole machine, each core and each
    /// level of `layout`, and the load averages.
    ///
    /// A share is `.unknown(.notReported)` on the first read, when the context says something came between the two
    /// reads, and when the number of cores changed. A core whose counters went backwards, or whose ticks stray from
    /// the other cores' (`withoutStrays`), has none, and nor has any group that holds it. A core whose counters did
    /// not move has none either, but adds no time to its groups, so their shares stand. Levels are read only with a
    /// layout; without one they are left out.
    static func readings(
        previous: CPUSnapshot?,
        current: CPUSnapshot,
        context: SampleContext,
        layout: CoreLayout?
    ) -> MetricReadings {
        var readings: MetricReadings = [
            MetricID(CPUMetric.loadOneMinute): current.loadAverages.oneMinute,
            MetricID(CPUMetric.loadFiveMinutes): current.loadAverages.fiveMinutes,
            MetricID(CPUMetric.loadFifteenMinutes): current.loadAverages.fifteenMinutes,
        ]
        let deltas = coreDeltas(previous: previous, current: current, context: context)

        for (core, delta) in deltas.enumerated() {
            add(delta.flatMap(CPUShares.init), as: .core, instance: .index(core), to: &readings)
        }
        add(sum(deltas).flatMap(CPUShares.init), as: .machine, instance: nil, to: &readings)

        if let layout {
            // A layout made for another number of cores says nothing about these: every level is unknown.
            let fits = layout.levelOfCore.count == deltas.count
            for level in layout.levels {
                let members = zip(layout.levelOfCore, deltas).filter { $0.0 == level }.map(\.1)
                let delta = fits ? sum(members) : nil
                add(delta.flatMap(CPUShares.init), as: .level, instance: .index(level), to: &readings)
            }
        }
        return readings
    }

    /// Each current core's ticks since the previous read, `nil` where there is no figure. All `nil` when the reads do
    /// not follow each other or the number of cores changed.
    static func coreDeltas(previous: CPUSnapshot?, current: CPUSnapshot, context: SampleContext) -> [TickDelta?] {
        guard let previous, context.continuousElapsed != nil, previous.cores.count == current.cores.count else {
            return Array(repeating: nil, count: current.cores.count)
        }
        return withoutStrays(zip(previous.cores, current.cores).map { TickDelta(from: $0, to: $1) })
    }

    /// The same deltas, with `nil` for a core whose ticks stray from the median core's by more than `strayTicks`
    /// plus `strayShare` of the median.
    ///
    /// Every core counts the same time, so over one interval their ticks agree to within a few. A core's idle counter
    /// can read ahead and later step back; a read that lands while it is ahead gives that core too many ticks in one
    /// interval and too few in the next, and this finds both. The other cores are the reference rather than the
    /// interval's length, because a sleep inside an interval stops every core alike. Cores that did not move are left
    /// as they are and are not part of the median. With fewer than two cores that moved, there is nothing to compare.
    static func withoutStrays(_ deltas: [TickDelta?]) -> [TickDelta?] {
        let totals = deltas.compactMap { $0?.total }.filter { $0 > 0 }.sorted()
        guard totals.count >= 2 else { return deltas }
        let middle = totals.count / 2
        let median = totals.count.isMultiple(of: 2)
            ? (Double(totals[middle - 1]) + Double(totals[middle])) / 2
            : Double(totals[middle])
        let allowed = strayTicks + strayShare * median
        return deltas.map { delta in
            guard let delta, delta.total > 0 else { return delta }
            return abs(Double(delta.total) - median) <= allowed ? delta : nil
        }
    }

    /// The ticks of several cores added up, or `nil` when any of them has no figure or there are none.
    static func sum(_ deltas: [TickDelta?]) -> TickDelta? {
        guard !deltas.isEmpty else { return nil }
        var total = TickDelta.zero
        for delta in deltas {
            guard let delta else { return nil }
            total += delta
        }
        return total
    }

    /// Adds one group's three readings: its shares, or `.unknown(.notReported)` for each when it has none.
    private static func add(
        _ shares: CPUShares?,
        as names: Names,
        instance: MetricInstance?,
        to readings: inout MetricReadings
    ) {
        let unknown = Observed<Double>.unknown(.notReported)
        readings[MetricID(names.usage, instance: instance)] = shares.map { .known($0.usage) } ?? unknown
        readings[MetricID(names.user, instance: instance)] = shares.map { .known($0.user) } ?? unknown
        readings[MetricID(names.system, instance: instance)] = shares.map { .known($0.system) } ?? unknown
    }
}
