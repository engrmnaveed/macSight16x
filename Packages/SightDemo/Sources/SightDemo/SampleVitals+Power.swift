// SPDX-License-Identifier: Apache-2.0

import SightVitals

extension SampleVitals {
    /// The rule of the live battery and power sources: every five seconds while watched, every minute otherwise.
    static let powerRule = SamplingRule(whileWatched: .seconds(5), otherwise: .seconds(60))

    /// The battery's charge: 78% at now (the guide), down from 94% at 09:02 in whole percents, as Apple's batteries
    /// report their capacity in percent. That pace, about 16% an hour, fits the 5 h 12 min the guide gives.
    static let batteryCharge = VitalsCurve(seed: 501, bounds: 0 ... 1, step: .parts(100), [
        (at(9, 2), 0.94), (now, 0.78),
    ])

    /// The system's estimate of the time left, in whole minutes: 5 h 12 min at now (the guide). It dips while npm
    /// installs at 09:14 and recovers.
    static let batteryTimeToEmpty = VitalsCurve(seed: 502, ripple: .absolute(90), step: .multiple(60), [
        (at(9, 2), 22560), (at(9, 14), 21600), (at(9, 15), 17400), (at(9, 18), 20400), (at(9, 40), 19800),
        (at(10, 1, 50), 19200), (at(10, 1, 57), 18600), (now, 18720),
    ])

    /// The battery source, on battery all hour. Its table is the live source's on a Mac whose battery publishes its
    /// current but not its voltage, health or design capacity (vitals/battery.md). Time to full does not apply while
    /// the battery runs down. The current has no reading: which sign the system gives it while discharging is still
    /// to be verified on a real Mac, so demo mode states none.
    static func battery() -> DemoSourceVitals {
        DemoSourceVitals(
            id: BatteryMetric.source,
            capabilities: SourceCapabilities(
                coverage: exact([
                    BatteryMetric.charge, BatteryMetric.state, BatteryMetric.timeToEmpty, BatteryMetric.timeToFull,
                    BatteryMetric.current,
                ]),
                rule: powerRule
            ),
            facts: nil,
            series: [
                DemoSeries(BatteryMetric.charge, curve: batteryCharge)
                    .before { .known(BatteryHistory.charge(secondsBeforeNow: $0)) },
                DemoSeries(BatteryMetric.state, constant: Double(BatteryState.onBattery.rawValue))
                    .before { .known(Double(BatteryHistory.state(secondsBeforeNow: $0).rawValue)) },
                DemoSeries(BatteryMetric.timeToEmpty, curve: batteryTimeToEmpty)
                    .before { BatteryHistory.timeToEmpty(secondsBeforeNow: $0) },
                DemoSeries(notReported: BatteryMetric.timeToFull)
                    .before { BatteryHistory.timeToFull(secondsBeforeNow: $0) },
                DemoSeries(notReported: BatteryMetric.current),
            ]
        )
    }

    /// The power source: on battery with no adapter connected, Low Power Mode off, and no UPS. The adapter's rating is
    /// covered on a Mac with a battery, and has no reading while none is connected.
    static func power() -> DemoSourceVitals {
        var coverage = exact([PowerMetric.supply, PowerMetric.lowPowerMode, PowerMetric.adapterRating])
        coverage[PowerMetric.upsCharge] = .sampled
        return DemoSourceVitals(
            id: PowerFacts.source,
            capabilities: SourceCapabilities(coverage: coverage, rule: powerRule),
            facts: PowerFacts(hasBattery: true, adapter: nil),
            series: [
                DemoSeries(PowerMetric.supply, constant: Double(PowerSupply.battery.rawValue))
                    .before { .known(Double(BatteryHistory.supply(secondsBeforeNow: $0).rawValue)) },
                DemoSeries(PowerMetric.lowPowerMode, constant: Double(LowPowerMode.disabled.rawValue)),
                DemoSeries(notReported: PowerMetric.adapterRating),
            ]
        )
    }
}
