// SPDX-License-Identifier: Apache-2.0

/// A value for each second of the demo hour: a straight line between fixed points, with a fixed ripple on top.
///
/// Made only of addition, subtraction, multiplication, division and an integer hash, so it gives the same number on
/// every run and every Mac: no clock, no random number generator, and no sine or exponent, whose last bits can differ
/// between system libraries. The ripple is zero at "now", so the value there is the last anchor's, bounded and
/// rounded to the step.
///
/// Before the hour a curve holds its first value, and a curve with a shape (`HistoryShape`) moves it by the shape's
/// factor, so the same curve serves the history. The hour's own values do not change.
struct VitalsCurve: Sendable {
    /// A value the line passes through, at a clock time of the sample day in seconds from midnight.
    struct Anchor: Sendable {
        let time: Int
        let value: Double
    }

    /// How far the ripple can move a value from the line.
    enum Ripple: Sendable {
        /// Up to this much either way, in the metric's unit.
        case absolute(Double)
        /// Up to this share of the line's value either way.
        case relative(Double)
    }

    /// What every value is rounded to.
    enum Step: Sendable {
        /// The nearest whole multiple of this, such as a 16 KiB page or a whole minute.
        case multiple(Double)
        /// The nearest whole number of these parts of one, such as 100 for a charge read in whole percents.
        case parts(Double)
    }

    /// The points the line passes through, in time order. Before the first it holds the first value.
    let anchors: [Anchor]
    let ripple: Ripple?
    let seed: UInt64
    let bounds: ClosedRange<Double>
    let step: Step?
    /// How the line moves before the hour, or `nil` to hold its first value.
    let shape: HistoryShape?

    /// Makes a curve through `anchors`, given as clock times of the sample day (seconds from midnight) and values. The
    /// last one should be at "now", 10:02.
    init(
        seed: UInt64,
        ripple: Ripple? = nil,
        bounds: ClosedRange<Double> = 0 ... .greatestFiniteMagnitude,
        step: Step? = nil,
        shape: HistoryShape? = nil,
        _ anchors: [(Int, Double)]
    ) {
        self.anchors = anchors.map { Anchor(time: $0.0, value: $0.1) }.sorted { $0.time < $1.time }
        self.ripple = ripple
        self.seed = seed
        self.bounds = bounds
        self.step = step
        self.shape = shape
    }

    /// The value a number of whole seconds before "now".
    func value(secondsBeforeNow seconds: Int) -> Double {
        var line = line(at: SampleDay.now - seconds)
        if let shape, seconds > DemoVitals.hourSeconds {
            line *= shape.factor(secondsBeforeNow: seconds)
        }
        var value = line
        if let ripple, seconds != 0 {
            let swing = 2 * Self.noise(seed: seed, second: seconds) - 1
            switch ripple {
            case let .absolute(size): value += size * swing
            case let .relative(share): value += line * share * swing
            }
        }
        value = min(max(value, bounds.lowerBound), bounds.upperBound)
        switch step {
        case let .multiple(size): return (value / size).rounded() * size
        case let .parts(count): return (value * count).rounded() / count
        case nil: return value
        }
    }

    /// The line's value at a clock time of the sample day.
    private func line(at time: Int) -> Double {
        guard let first = anchors.first, let last = anchors.last else { return bounds.lowerBound }
        if time <= first.time {
            return first.value
        }
        if time >= last.time {
            return last.value
        }
        let after = anchors.firstIndex { $0.time > time } ?? anchors.count - 1
        let from = anchors[after - 1]
        let to = anchors[after]
        return from.value + (to.value - from.value) * Double(time - from.time) / Double(to.time - from.time)
    }

    /// A number from 0 up to 1 that depends only on a seed and a second.
    static func noise(seed: UInt64, second: Int) -> Double {
        let mixed = mix(seed &+ UInt64(truncatingIfNeeded: second) &* 0x9E37_79B9_7F4A_7C15)
        return Double(mixed >> 11) / 9_007_199_254_740_992 // 2^53: the top 53 bits as a fraction
    }

    /// SplitMix64's mixing function: every bit of the result depends on every bit of the input.
    static func mix(_ input: UInt64) -> UInt64 {
        var value = input
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
