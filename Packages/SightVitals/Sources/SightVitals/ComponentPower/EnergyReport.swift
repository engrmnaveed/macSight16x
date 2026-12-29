// SPDX-License-Identifier: Apache-2.0

import SightCore

/// How much energy each part of the Mac had used when a report was made, as its counters have it. Pure: no system
/// call, no clock.
///
/// A counter runs from some moment before the report on, so one report alone gives no power. Two do.
struct EnergyReport: Sendable, Equatable {
    /// One channel's counter.
    struct Counter: Sendable, Equatable {
        let value: Int64
        let unit: EnergyUnit
    }

    /// The counters of each part, by the names of their channels. A part whose counters cannot be used is not in it.
    private let counters: [PowerComponent: [String: Counter]]

    /// Takes what the channels gave. A part is left out, all of it, when one of its channels counts in no unit the
    /// project knows, is below zero, or is there twice, since nothing says which of the two to believe. So is one that
    /// cannot be off and has not counted anything.
    init(_ channels: [ReportedChannel]) {
        var counters: [PowerComponent: [String: Counter]] = [:]
        var unusable: Set<PowerComponent> = []
        for channel in channels {
            guard let component = PowerComponent(channelNamed: channel.name) else { continue }
            guard let unit = channel.unit.flatMap(EnergyUnit.init(label:)), channel.value >= 0,
                  counters[component]?[channel.name] == nil
            else {
                unusable.insert(component)
                continue
            }
            counters[component, default: [:]][channel.name] = Counter(value: channel.value, unit: unit)
        }
        self.counters = counters.filter { component, counted in
            !unusable.contains(component) && (component.canBeOff || counted.values.contains { $0.value > 0 })
        }
    }

    /// The parts that have counters that can be used.
    var components: Set<PowerComponent> {
        Set(counters.keys)
    }

    /// Whether every counter of an earlier report is still there and has not gone backwards.
    func follows(_ earlier: EnergyReport) -> Bool {
        earlier.components.allSatisfy { joules($0, since: earlier) != nil }
    }

    /// The parts of which a counter has gone up since an earlier report. A counter that never does counts nothing.
    func moved(since earlier: EnergyReport) -> Set<PowerComponent> {
        components.filter { component in
            let before = earlier.counters[component] ?? [:]
            return counters[component]?.contains { name, counter in
                before[name].map { $0.unit == counter.unit && counter.value > $0.value } ?? false
            } ?? false
        }
    }

    /// How many counters each part is the sum of. A part whose counters cannot be used is not in it.
    var channels: [PowerComponent: Int] {
        counters.mapValues(\.count)
    }

    /// The power each of these parts used on average since an earlier report, `seconds` before this one. `whole` says
    /// how many counters each is the sum of when it has them all: with fewer it is unknown, since the sum of the rest
    /// would be a smaller figure under the same name. It is unknown too for a part without counters in either report,
    /// with other counters than before, or with one that went backwards, and when the figure is one the part cannot
    /// have.
    func readings(
        of whole: [PowerComponent: Int], since earlier: EnergyReport, seconds: Double
    ) -> MetricReadings {
        var readings = Self.unknown(whole.keys)
        for (component, count) in whole where counters[component, default: [:]].count >= count {
            guard let joules = joules(component, since: earlier) else { continue }
            let watts = joules / seconds
            if component.canUse(watts) {
                readings[MetricID(component.metric)] = .known(watts)
            }
        }
        return readings
    }

    /// The readings of these parts while there is nothing to compare a report with.
    static func unknown(_ components: some Sequence<PowerComponent>) -> MetricReadings {
        var readings: MetricReadings = [:]
        for component in components {
            readings[MetricID(component.metric)] = .unknown(.notReported)
        }
        return readings
    }

    /// The energy a part used since an earlier report, or `nil` when the two cannot be compared.
    private func joules(_ component: PowerComponent, since earlier: EnergyReport) -> Double? {
        guard let now = counters[component], let before = earlier.counters[component], now.count == before.count else {
            return nil
        }
        var joules = 0.0
        for (name, counter) in now {
            guard let old = before[name], old.unit == counter.unit, counter.value >= old.value else { return nil }
            joules += Double(counter.value - old.value) * counter.unit.joules
        }
        return joules
    }
}
