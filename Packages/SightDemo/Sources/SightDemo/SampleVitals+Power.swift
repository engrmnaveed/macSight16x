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

    /// The battery's voltage, in whole millivolts: 12.27 V at now, which is made up, as the guide gives none. It falls
    /// with the charge, as `BatteryHistory` has it before the hour, and sags while npm installs at 09:14.
    static let batteryVoltage = VitalsCurve(
        seed: 503, ripple: .absolute(0.008), bounds: 10 ... 14, step: .parts(1000), [
            (at(9, 2), 12.514), (at(9, 14), 12.46), (at(9, 14, 10), 12.31), (at(9, 15, 20), 12.31), (at(9, 16), 12.45),
            (now, 12.27),
        ]
    )

    /// The battery's charge cycles and its maximum capacity: the battery dropdown's frame (A7e).
    static let batteryCycles = 212
    static let batteryMaximumCapacity = 0.91

    /// The power the Mac draws, in whole milliwatts: 14.2 W at now (the guide). It follows the processor, with the
    /// install at 09:14, and before the hour the processor's rhythm.
    private static let powerDrawn = VitalsCurve(
        seed: 511, ripple: .relative(0.04), bounds: 2 ... 100, step: .parts(1000), shape: SampleHistory.load, [
            (at(9, 2), 13.1), (at(9, 12), 13.4), (at(9, 13), 15.2), (at(9, 14), 16.0), (at(9, 15), 27.5),
            (at(9, 16), 24.0), (at(9, 17), 15.0), (at(9, 26), 14.8), (at(9, 27), 16.1), (at(9, 28), 14.0),
            (at(9, 40), 13.6), (at(9, 58), 13.9), (at(9, 59), 15.4), (now, 14.2),
        ]
    )

    /// The power drawn a number of seconds before "now". The system changes the figure about once a minute
    /// (vitals/battery.md), so each one holds until the next minute's.
    static func powerDraw(secondsBeforeNow seconds: Int) -> Double {
        powerDrawn.value(secondsBeforeNow: (seconds + 59) / 60 * 60)
    }

    /// The battery source, on battery all hour. Its table is the live source's on a Mac whose battery gives everything
    /// but its health, part of it through its registry entry (vitals/battery.md). Time to full does not apply while
    /// the battery runs down. The current has no reading: which sign the system gives it while discharging is still
    /// to be verified on a real Mac, so demo mode states none.
    static func battery() -> DemoSourceVitals {
        DemoSourceVitals(
            id: BatteryMetric.source,
            capabilities: SourceCapabilities(
                coverage: exact([
                    BatteryMetric.charge, BatteryMetric.state, BatteryMetric.timeToEmpty, BatteryMetric.timeToFull,
                    BatteryMetric.current, BatteryMetric.voltage, BatteryMetric.maximumCapacity, BatteryMetric.cycles,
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
                DemoSeries(BatteryMetric.voltage, curve: batteryVoltage)
                    .before { .known(BatteryHistory.voltage(secondsBeforeNow: $0)) },
                DemoSeries(BatteryMetric.maximumCapacity, constant: batteryMaximumCapacity),
                DemoSeries(BatteryMetric.cycles, constant: Double(batteryCycles))
                    .before { .known(Double(BatteryHistory.cycles(secondsBeforeNow: $0))) },
            ]
        )
    }

    /// The power source: on battery with no adapter connected, Low Power Mode off, and no UPS. The adapter's rating is
    /// covered on a Mac with a battery, and has no reading while none is connected.
    static func power() -> DemoSourceVitals {
        var coverage = exact([
            PowerMetric.supply, PowerMetric.lowPowerMode, PowerMetric.adapterRating, PowerMetric.draw,
        ])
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
                DemoSeries(PowerMetric.draw) { powerDraw(secondsBeforeNow: $0) },
            ]
        )
    }

    // MARK: - The sample Mac without a battery

    /// The battery source on a Mac without a battery: it says the hardware is not there, and reads nothing.
    static func noBattery() -> DemoSourceVitals {
        DemoSourceVitals(id: BatteryMetric.source, capabilities: .unavailable(.hardwareAbsent), facts: nil, series: [])
    }

    /// The power source on a Mac without a battery: on mains power throughout, Low Power Mode off, and no UPS. The
    /// adapter's rating is not covered, as on a live Mac with neither a battery nor an adapter, and nor is the power
    /// drawn, which the live source reads from the battery's registry entry (vitals/battery.md).
    static func mainsPower() -> DemoSourceVitals {
        var coverage = exact([PowerMetric.supply, PowerMetric.lowPowerMode])
        coverage[PowerMetric.upsCharge] = .sampled
        return DemoSourceVitals(
            id: PowerFacts.source,
            capabilities: SourceCapabilities(coverage: coverage, rule: powerRule),
            facts: PowerFacts(hasBattery: false, adapter: nil),
            series: [
                DemoSeries(PowerMetric.supply, constant: Double(PowerSupply.external.rawValue)),
                DemoSeries(PowerMetric.lowPowerMode, constant: Double(LowPowerMode.disabled.rawValue)),
            ]
        )
    }
}
