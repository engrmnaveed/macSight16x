// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightVitals

/// The sample Mac's temperatures, fans, thermal state and the power of three parts of its chip.
///
/// The guide gives each one's value at "now" but for the average of the numbered sensors and the thermal state, which
/// no screen shows. The hour before is made up and follows the processor: the install at 09:14 warms the Mac, and its
/// fans speed up a little later than it does.
extension SampleVitals {
    // MARK: - Temperatures

    /// The rule of the live temperature source: every two seconds while watched, and not at all otherwise. So history
    /// has nothing of it from before the sample hour (`DemoHistory`).
    static let temperatureRule = SamplingRule(whileWatched: .seconds(2), otherwise: nil)

    /// The hottest of the numbered sensors: 58 °C at now (the guide).
    static let hottestSensor = temperature(seed: 601, ripple: 0.6, [
        (at(9, 2), 54), (at(9, 12), 54.5), (at(9, 13), 57), (at(9, 14), 60), (at(9, 15), 78), (at(9, 16), 76),
        (at(9, 18), 64), (at(9, 26), 57), (at(9, 27), 60), (at(9, 29), 56), (at(9, 40), 55), (at(9, 58), 55.5),
        (at(9, 59), 57.5), (now, 58),
    ])

    /// The average of the numbered sensors, made up: some degrees below the hottest at every second.
    static let averageSensor = temperature(seed: 602, ripple: 0.3, [
        (at(9, 2), 47), (at(9, 12), 47.5), (at(9, 14), 50), (at(9, 15), 64), (at(9, 16), 65), (at(9, 18), 56),
        (at(9, 26), 50), (at(9, 40), 48), (now, 50),
    ])

    /// The SSD's temperature: 41 °C at now (the guide), warmest while the install writes to it.
    static let ssdTemperature = temperature(seed: 603, ripple: 0.3, [
        (at(9, 2), 38.5), (at(9, 14), 39), (at(9, 15), 47), (at(9, 20), 42), (at(9, 40), 40), (at(10, 1, 50), 40.5),
        (now, 41),
    ])

    /// The battery's temperature: 33 °C at now (the guide). It warms and cools slowly.
    static let batteryTemperature = temperature(seed: 604, ripple: 0.1, [
        (at(9, 2), 32), (at(9, 14), 32.2), (at(9, 24), 33.6), (at(9, 45), 33.1), (now, 33),
    ])

    /// A temperature in tenths of a degree Celsius.
    private static func temperature(seed: UInt64, ripple: Double, _ anchors: [(Int, Double)]) -> VitalsCurve {
        VitalsCurve(seed: seed, ripple: .absolute(ripple), bounds: 10 ... 110, step: .parts(10), anchors)
    }

    /// The temperature source. The hottest of all is the highest of the parts at each second, as the live source works
    /// it out. A Mac without a battery has no sensor in one.
    static func temperature(hasBattery: Bool) -> DemoSourceVitals {
        let parts = [hottestSensor, ssdTemperature] + (hasBattery ? [batteryTemperature] : [])
        var series = [
            DemoSeries(TemperatureMetric.hottest) { second in
                parts.map { $0.value(secondsBeforeNow: second) }.reduce(-.infinity, max)
            },
            DemoSeries(TemperatureMetric.sensorsHottest, curve: hottestSensor),
            DemoSeries(TemperatureMetric.sensorsAverage, curve: averageSensor),
            DemoSeries(TemperatureMetric.ssd, curve: ssdTemperature),
        ]
        if hasBattery {
            series.append(DemoSeries(TemperatureMetric.battery, curve: batteryTemperature))
        }
        return DemoSourceVitals(
            id: TemperatureMetric.source,
            capabilities: SourceCapabilities(coverage: exact(series.map(\.id.name)), rule: temperatureRule),
            facts: nil,
            series: series
        )
    }

    // MARK: - Fans

    /// The slowest and the fastest a sample fan is made to turn, in revolutions per minute. Made up.
    static let fanLimits = (minimum: 2300.0, maximum: 6000.0)

    /// The two fans: 2,350 and 2,330 rpm at now (the guide).
    static let fanSpeeds = [
        fanSpeed(seed: 611, idle: 2332, busy: 3600, atNow: 2350),
        fanSpeed(seed: 612, idle: 2316, busy: 3560, atNow: 2330),
    ]

    /// A fan's speed in whole revolutions per minute: just above its slowest, and faster for some minutes after the
    /// install.
    private static func fanSpeed(seed: UInt64, idle: Double, busy: Double, atNow: Double) -> VitalsCurve {
        VitalsCurve(
            seed: seed, ripple: .absolute(8), bounds: fanLimits.minimum ... fanLimits.maximum, step: .multiple(1), [
                (at(9, 2), idle), (at(9, 14, 20), idle), (at(9, 15, 10), busy), (at(9, 17), busy), (at(9, 22), idle),
                (at(10, 1), idle), (now, atNow),
            ]
        )
    }

    /// The share of the hour's work below which the sample Mac needs no fan: they stand still at night, as the fans of
    /// a Mac with little to do were seen to (vitals/fans.md).
    static let quietShare = 0.6

    /// The fan source. It is read while nobody looks as well, so its history goes back as far as the others'.
    static func fans() -> DemoSourceVitals {
        DemoSourceVitals(
            id: FanMetric.source,
            capabilities: SourceCapabilities(coverage: exact([FanMetric.speed])),
            facts: FanFacts(fans: fanSpeeds.indices.map {
                FanFacts.Fan(index: $0, minimum: .known(fanLimits.minimum), maximum: .known(fanLimits.maximum))
            }),
            series: fanSpeeds.enumerated().map { index, speed in
                DemoSeries(FanMetric.speed, .index(index), curve: speed).before { seconds in
                    let isQuiet = SampleHistory.load.factor(secondsBeforeNow: seconds) < quietShare
                    return .known(isQuiet ? 0 : speed.value(secondsBeforeNow: seconds))
                }
            }
        )
    }

    // MARK: - The thermal state

    /// The thermal source: within normal limits throughout, the install included.
    static func thermal() -> DemoSourceVitals {
        DemoSourceVitals(
            id: ThermalMetric.source,
            capabilities: SourceCapabilities(coverage: exact([ThermalMetric.level])),
            facts: nil,
            series: [DemoSeries(ThermalMetric.level, constant: Double(ThermalLevel.nominal.rawValue))]
        )
    }

    // MARK: - The power of the parts

    /// The rule of the live component power source: every five seconds while watched, and not at all otherwise.
    static let componentPowerRule = SamplingRule(whileWatched: .seconds(5), otherwise: nil)

    /// The processor's power: 6.1 W at now (the guide), and near it for the half minute before, since the screen shows
    /// the mean of that. It follows the power the whole Mac draws, and is less than that at every second. That one
    /// changes once a minute, so this one rises with the install at the minute too.
    static let processorPower = partPower(seed: 621, ripple: 0.03, [
        (at(9, 2), 4.6), (at(9, 12), 4.8), (at(9, 13), 6.2), (at(9, 14, 59), 7), (at(9, 15), 16.5), (at(9, 16), 13.8),
        (at(9, 17), 6.4), (at(9, 26), 6), (at(9, 27), 7.2), (at(9, 28), 5.3), (at(9, 40), 4.9), (at(9, 58), 5.2),
        (at(9, 59), 6.6), (at(10, 1), 6.1), (now, 6.1),
    ])

    /// The memory's power: 1.2 W at now (the guide), and near it for the half minute before.
    static let memoryPower = partPower(seed: 622, ripple: 0.02, [
        (at(9, 2), 0.9), (at(9, 14), 1), (at(9, 15), 2.6), (at(9, 17), 1.1), (at(9, 40), 0.9), (at(10, 1), 1.2),
        (now, 1.2),
    ])

    /// A part's power in whole milliwatts.
    private static func partPower(seed: UInt64, ripple: Double, _ anchors: [(Int, Double)]) -> VitalsCurve {
        VitalsCurve(seed: seed, ripple: .absolute(ripple), bounds: 0 ... 60, step: .parts(1000), anchors)
    }

    /// The component power source. Nothing uses the Neural Engine all hour: 0 W (the guide).
    static func componentPower() -> DemoSourceVitals {
        DemoSourceVitals(
            id: ComponentPowerMetric.source,
            capabilities: SourceCapabilities(
                coverage: exact([ComponentPowerMetric.cpu, ComponentPowerMetric.memory, ComponentPowerMetric.neural]),
                rule: componentPowerRule
            ),
            facts: nil,
            series: [
                DemoSeries(ComponentPowerMetric.cpu, curve: processorPower),
                DemoSeries(ComponentPowerMetric.memory, curve: memoryPower),
                DemoSeries(ComponentPowerMetric.neural, constant: 0),
            ]
        )
    }
}
