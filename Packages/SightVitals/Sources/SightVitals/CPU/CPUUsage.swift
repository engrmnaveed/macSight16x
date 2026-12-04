// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Turns two reads of the CPU's counters into readings. Pure: no system calls and no clock.
enum CPUUsage {
    /// The four names of one group of cores: the whole machine, one core, or one level.
    struct Names: Sendable {
        let usage: MetricName
        let user: MetricName
        let system: MetricName
        let idle: MetricName

        var all: [MetricName] {
            [usage, user, system, idle]
        }

        static let machine = Names(
            usage: CPUMetric.usage,
            user: CPUMetric.user,
            system: CPUMetric.system,
            idle: CPUMetric.idle
        )
        static let core = Names(
            usage: CPUMetric.coreUsage,
            user: CPUMetric.coreUser,
            system: CPUMetric.coreSystem,
            idle: CPUMetric.coreIdle
        )
        static let level = Names(
            usage: CPUMetric.levelUsage,
            user: CPUMetric.levelUser,
            system: CPUMetric.levelSystem,
            idle: CPUMetric.levelIdle
        )
    }

    /// The load average names, which every Mac gives.
    static let loadNames = [CPUMetric.loadOneMinute, CPUMetric.loadFiveMinutes, CPUMetric.loadFifteenMinutes]

    /// Readings for one read: the shares of time in each state since the previous read for the whole machine, each
    /// core and each level of `layout`, and the load averages.
    ///
    /// A share is `.unknown(.notReported)` on the first read, when the context says something came between the two
    /// reads, when the number of cores changed, for a core whose counters went backwards or did not move, and for a
    /// group that holds such a core. Levels are read only with a layout; without one they are left out.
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
        return zip(previous.cores, current.cores).map { TickDelta(from: $0, to: $1) }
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

    /// Adds one group's four readings: its shares, or `.unknown(.notReported)` for each when it has none.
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
        readings[MetricID(names.idle, instance: instance)] = shares.map { .known($0.idle) } ?? unknown
    }
}
