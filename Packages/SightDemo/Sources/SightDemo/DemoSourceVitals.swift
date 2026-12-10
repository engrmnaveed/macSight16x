// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightVitals

/// One source of the demo hour: what it can tell, its facts, and how each of its metrics is read at each second.
struct DemoSourceVitals: Sendable {
    let id: MetricSourceID
    let capabilities: SourceCapabilities
    /// The source's facts, or `nil` for a source that has none, as the battery source has none.
    let facts: (any VitalsFacts)?
    /// Every metric the source reads, in a fixed order.
    let series: [DemoSeries]

    /// The seconds between two reads: the rule's interval while watched, as if someone watched the whole hour.
    var interval: Int {
        max(1, Int(capabilities.rule.whileWatched.components.seconds))
    }

    /// The same source reading only `series`, which are some of its own.
    func serving(_ series: [DemoSeries]) -> DemoSourceVitals {
        DemoSourceVitals(id: id, capabilities: capabilities, facts: facts, series: series)
    }

    /// What one read a number of seconds before "now" returns.
    func readings(secondsBeforeNow seconds: Int) -> MetricReadings {
        Dictionary(series.map { ($0.id, $0.reading(seconds)) }, uniquingKeysWith: { first, _ in first })
    }
}

/// One metric of the demo hour, and its reading a number of seconds before "now".
struct DemoSeries: Sendable {
    let id: MetricID
    let reading: @Sendable (Int) -> Observed<Double>
    /// The counter this series counts, when it is a byte counter, so the history can carry it back past the hour.
    let counter: DemoCounter?
    /// What the series reads more than an hour before "now", when that is not the same function as the hour's: a
    /// figure that follows a model of its own before the hour, as the battery does.
    let earlier: (@Sendable (Int) -> Observed<Double>)?

    private init(
        id: MetricID,
        reading: @escaping @Sendable (Int) -> Observed<Double>,
        counter: DemoCounter? = nil,
        earlier: (@Sendable (Int) -> Observed<Double>)? = nil
    ) {
        self.id = id
        self.reading = reading
        self.counter = counter
        self.earlier = earlier
    }

    /// A metric whose every reading is known.
    init(_ name: MetricName, _ instance: MetricInstance? = nil, value: @escaping @Sendable (Int) -> Double) {
        self.init(id: MetricID(name, instance: instance), reading: { .known(value($0)) })
    }

    /// A byte count: what `counter` says, carried back by its rate before the hour.
    init(_ name: MetricName, _ instance: MetricInstance? = nil, count counter: DemoCounter) {
        self.init(
            id: MetricID(name, instance: instance),
            reading: { .known(counter.count(secondsBeforeNow: $0)) },
            counter: counter
        )
    }

    /// The same metric reading `earlier` more than an hour before "now". The hour is unchanged.
    func before(_ earlier: @escaping @Sendable (Int) -> Observed<Double>) -> DemoSeries {
        DemoSeries(id: id, reading: reading, counter: counter, earlier: earlier)
    }

    /// A metric whose readings follow a curve.
    init(_ name: MetricName, _ instance: MetricInstance? = nil, curve: VitalsCurve) {
        self.init(name, instance) { curve.value(secondsBeforeNow: $0) }
    }

    /// A metric that keeps one known value all hour.
    init(_ name: MetricName, _ instance: MetricInstance? = nil, constant: Double) {
        self.init(name, instance) { _ in constant }
    }

    /// A metric the source covers that has no reading all hour: it does not apply now, as the time to full while the
    /// battery runs down.
    init(notReported name: MetricName) {
        self.init(id: MetricID(name), reading: { _ in .unknown(.notReported) })
    }
}

/// A byte counter read every second whose every step is the bytes its rate says passed in that second.
///
/// A rate read at a time is the bytes counted in the second before it, as a source works it out from two reads a
/// second apart. So the count one second earlier is the count now less the rate now, and the counter and its rate
/// agree exactly at every read.
struct DemoCounter: Sendable {
    let rate: VitalsCurve
    private let count: Double
    /// The bytes counted in the last `n` seconds before "now", for `n` from 0 to an hour.
    private let counted: [Double]

    /// A counter that reads `count` at "now" and moves at `rate`. The rate's values are whole bytes.
    init(_ count: Double, rate: VitalsCurve) {
        self.rate = rate
        self.count = count
        var counted = [0.0]
        counted.reserveCapacity(DemoVitals.hourSeconds + 1)
        for second in 0 ..< DemoVitals.hourSeconds {
            counted.append(counted[second] + rate.value(secondsBeforeNow: second))
        }
        self.counted = counted
    }

    /// The count a number of seconds before "now".
    func count(secondsBeforeNow seconds: Int) -> Double {
        count - counted[min(max(seconds, 0), counted.count - 1)]
    }

    /// The rate a number of seconds before "now".
    func rate(secondsBeforeNow seconds: Int) -> Double {
        rate.value(secondsBeforeNow: seconds)
    }
}
