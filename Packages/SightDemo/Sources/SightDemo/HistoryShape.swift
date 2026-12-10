// SPDX-License-Identifier: Apache-2.0

/// How a figure moved before the sample hour: its daily rhythm, how weekends and single days differ, a slow trend over
/// the weeks, and now and then a burst.
///
/// A curve with a shape multiplies its line by `factor(secondsBeforeNow:)` for every second older than the hour, so
/// the figures that are worked out from it (a total that adds two curves, a core's share, memory that is left over)
/// keep their relations at every second. The factor is 1 where the hour begins and moves away from 1 smoothly: the
/// rhythm is a line between fixed points, a day's difference from the others is a line between the days' noons, and
/// a weekend begins and ends over a few hours around midnight, so no figure steps where a day turns.
///
/// Made only of addition, subtraction, multiplication, division and `VitalsCurve`'s integer hash, so it gives the same
/// number on every run and every Mac. It knows the sample day only as seconds before "now": the sample day is a
/// Wednesday, and "now" is 10:02.
struct HistoryShape: Sendable {
    /// A factor at a clock time of a day, in seconds from midnight.
    struct Rhythm: Sendable {
        let time: Int
        let factor: Double
    }

    /// A factor at a number of days before "now".
    struct Trend: Sendable {
        let days: Double
        let factor: Double
    }

    /// Now and then a stretch of five minutes much busier than the rest.
    struct Burst: Sendable {
        /// The share of five-minute stretches that are bursts.
        let chance: Double
        /// How much more a burst can add: the factor grows by up to this many times itself.
        let size: Double
    }

    /// The seconds in a day.
    static let day = 86400

    /// What the hour's start counts as, so the factor is 1 there: 09:02, the first anchor of every curve.
    private static let seam = DemoVitals.hourSeconds

    /// The seconds after the hour's start in which there is no burst.
    static let burstFree = 1800

    let seed: UInt64
    /// The rhythm of a day, in time order from midnight to the next midnight (the first and last factor should agree).
    let daily: [Rhythm]
    /// What Saturday and Sunday multiply the rhythm by.
    let weekend: Double
    /// How far one day's factor can differ from the sample day's, as a share, either way.
    let dayVariation: Double
    /// The slow change over the weeks, from "now" back.
    let trend: [Trend]
    let burst: Burst?

    /// Makes a shape. The sample day itself has no day variation, which is how the factor is 1 where the hour begins.
    init(
        seed: UInt64,
        daily: [(Int, Double)] = [],
        weekend: Double = 1,
        dayVariation: Double = 0,
        trend: [(Double, Double)] = [],
        burst: Burst? = nil
    ) {
        self.seed = seed
        self.daily = daily.map { Rhythm(time: $0.0, factor: $0.1) }.sorted { $0.time < $1.time }
        self.weekend = weekend
        self.dayVariation = dayVariation
        self.trend = trend.map { Trend(days: $0.0, factor: $0.1) }.sorted { $0.days < $1.days }
        self.burst = burst
    }

    /// What a figure's line is multiplied by a number of seconds before "now". Never negative.
    func factor(secondsBeforeNow seconds: Int) -> Double {
        let clock = SampleDay.now - seconds
        let day = Self.floorDivide(clock, Self.day)
        let time = clock - day * Self.day
        var factor = rhythm(at: time) / rhythm(at: SampleDay.at(9, 2))
        factor *= Self.blended(day: day, time: time) { Self.isWeekend($0) ? weekend : 1 }
        factor *= 1 + dayVariation * swing(seconds)
        factor *= trendFactor(secondsBeforeNow: seconds) / trendFactor(secondsBeforeNow: Self.seam)
        factor *= burstFactor(clock: clock, secondsBeforeNow: seconds)
        return max(factor, 0)
    }

    /// The rhythm at a clock time of a day: a line between its points, 1 where it has none.
    private func rhythm(at time: Int) -> Double {
        guard let first = daily.first, let last = daily.last else { return 1 }
        if time <= first.time {
            return first.factor
        }
        guard let after = daily.firstIndex(where: { $0.time > time }) else { return last.factor }
        let from = daily[after - 1]
        let to = daily[after]
        return from.factor + (to.factor - from.factor) * Double(time - from.time) / Double(to.time - from.time)
    }

    /// How far a day is from the sample day, from -1 to 1: a line between the days' noons, and 0 where the hour begins.
    private func swing(_ seconds: Int) -> Double {
        guard dayVariation != 0, seconds > Self.seam else { return 0 }
        // The noon of the day `j` days before the sample day is `j * 86400 - 7080` seconds before "now".
        let firstNoon = Self.day - 7080
        if seconds < firstNoon {
            return noon(1) * Double(seconds - Self.seam) / Double(firstNoon - Self.seam)
        }
        let index = (seconds + 7080) / Self.day
        let start = index * Self.day - 7080
        let share = Double(seconds - start) / Double(Self.day)
        return noon(index) + (noon(index + 1) - noon(index)) * share
    }

    /// The day's own swing at its noon.
    private func noon(_ index: Int) -> Double {
        2 * VitalsCurve.noise(seed: seed &+ 7, second: index) - 1
    }

    /// The slow change at a number of seconds before "now": a line between its points, held beyond them, 1 with none.
    private func trendFactor(secondsBeforeNow seconds: Int) -> Double {
        guard let first = trend.first, let last = trend.last else { return 1 }
        let days = Double(seconds) / Double(Self.day)
        if days <= first.days {
            return first.factor
        }
        guard let after = trend.firstIndex(where: { $0.days > days }) else { return last.factor }
        let from = trend[after - 1]
        let to = trend[after]
        return from.factor + (to.factor - from.factor) * (days - from.days) / (to.days - from.days)
    }

    /// A busy stretch of five minutes. None falls in the half hour before the hour's start, and they grow over the
    /// hour and a half after that, so a burst never begins where the hour does.
    private func burstFactor(clock: Int, secondsBeforeNow seconds: Int) -> Double {
        guard let burst, seconds > Self.seam + Self.burstFree else { return 1 }
        let block = Self.floorDivide(clock, 300)
        guard VitalsCurve.noise(seed: seed &+ 11, second: block) < burst.chance else { return 1 }
        let fade = min(1, Double(seconds - Self.seam - Self.burstFree) / 5400)
        return 1 + burst.size * VitalsCurve.noise(seed: seed &+ 12, second: block) * fade
    }

    /// Whether a day is a Saturday or a Sunday, given that day 0 is the sample day, a Wednesday.
    static func isWeekend(_ day: Int) -> Bool {
        ((2 + day) % 7 + 7) % 7 >= 5
    }

    /// A value of a day, blended with its neighbor's over the two hours either side of midnight, so a value that
    /// differs from day to day turns in a line rather than a step.
    static func blended(day: Int, time: Int, _ value: (Int) -> Double) -> Double {
        let edge = 7200
        if time < edge {
            let share = 0.5 + Double(time) / Double(2 * edge)
            return value(day - 1) + (value(day) - value(day - 1)) * share
        }
        if time > Self.day - edge {
            let share = Double(time - (Self.day - edge)) / Double(2 * edge)
            return value(day) + (value(day + 1) - value(day)) * share
        }
        return value(day)
    }

    /// Division that rounds toward negative infinity, so seconds before midnight fall on the day before.
    static func floorDivide(_ value: Int, _ divisor: Int) -> Int {
        let quotient = value / divisor
        return value % divisor < 0 ? quotient - 1 : quotient
    }
}
