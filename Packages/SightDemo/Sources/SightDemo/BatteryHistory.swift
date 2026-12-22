// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightVitals

/// One day of the sample Mac's battery: it comes off the charger in the morning, runs down while its person works,
/// goes back on the charger, charges to full and stays on it until the next morning.
///
/// Every time is a clock time of that day in seconds from midnight, and the day ends full, so each day stands alone
/// and the charge is continuous where one turns into the next.
struct BatteryDay: Sendable {
    /// How fast the battery charges, as a share of it an hour.
    static let chargeRate = 0.6

    /// When it came off the charger.
    let unplugged: Int
    /// How fast it runs down, as a share of it an hour.
    let drain: Double
    /// How low it was when it went back on the charger.
    let low: Double

    /// When it went back on the charger.
    var plugged: Int {
        unplugged + Int(((1 - low) / drain * 3600).rounded())
    }

    /// When it was full again.
    var full: Int {
        plugged + Int(((1 - low) / Self.chargeRate * 3600).rounded())
    }

    /// What the battery is doing at a clock time of the day.
    func state(at time: Int) -> BatteryState {
        if time < unplugged || time >= full {
            return .full
        }
        return time < plugged ? .onBattery : .charging
    }

    /// The charge, as a share of full, at a clock time of the day.
    func charge(at time: Int) -> Double {
        switch state(at: time) {
        case .full, .notCharging: 1
        case .onBattery: 1 - drain * Double(time - unplugged) / 3600
        case .charging: min(1, low + Self.chargeRate * Double(time - plugged) / 3600)
        }
    }
}

/// The sample Mac's battery over the weeks before the sample hour (`power` and `battery` metrics), in the same
/// seconds-before-"now" terms as the hour.
///
/// The sample day's morning is made to meet the hour: the Mac comes off the charger at 08:39 and runs down at 15% an
/// hour, which is 94% at 09:02 and a little over 6 hours left, as the hour begins. Every earlier day is its own:
/// a working day comes off between 08:20 and 09:30 and runs down at 14% to 17% an hour to between a quarter and
/// 45% before it is plugged in; a weekend day, off between 10:30 and 12:00, runs down slowly and is plugged in
/// at about 55% to 70%.
enum BatteryHistory {
    /// The day a number of whole days before the sample day: 0 is the sample day.
    static func day(_ index: Int) -> BatteryDay {
        if index == 0 {
            return BatteryDay(unplugged: SampleDay.at(8, 39), drain: 0.15, low: 0.30)
        }
        let first = VitalsCurve.noise(seed: 7001, second: index)
        let second = VitalsCurve.noise(seed: 7002, second: index)
        let third = VitalsCurve.noise(seed: 7003, second: index)
        if HistoryShape.isWeekend(index) {
            return BatteryDay(
                unplugged: SampleDay.at(10, 30) + Int(first * 90) * 60,
                drain: 0.08 + 0.02 * second,
                low: 0.55 + 0.15 * third
            )
        }
        return BatteryDay(
            unplugged: SampleDay.at(8, 20) + Int(first * 70) * 60,
            drain: 0.14 + 0.03 * second,
            low: 0.25 + 0.20 * third
        )
    }

    /// The number of the day a number of seconds before "now", as `day(_:)` takes it.
    private static func index(_ seconds: Int) -> Int {
        HistoryShape.floorDivide(SampleDay.now - seconds, HistoryShape.day)
    }

    /// The day and the clock time in it, a number of seconds before "now".
    private static func moment(_ seconds: Int) -> (day: BatteryDay, time: Int) {
        let index = index(seconds)
        return (day(index), SampleDay.now - seconds - index * HistoryShape.day)
    }

    /// What the battery is doing, a number of seconds before "now".
    static func state(secondsBeforeNow seconds: Int) -> BatteryState {
        let (day, time) = moment(seconds)
        return day.state(at: time)
    }

    /// The charge, as a share of full in whole percents.
    static func charge(secondsBeforeNow seconds: Int) -> Double {
        let (day, time) = moment(seconds)
        return (day.charge(at: time) * 100).rounded() / 100
    }

    /// The voltage, in whole millivolts: it follows the charge, 1.5 V from empty to full, and is a quarter of a volt
    /// higher on the charger. It meets the hour's first, 12.514 V.
    static func voltage(secondsBeforeNow seconds: Int) -> Double {
        let (day, time) = moment(seconds)
        let lift = day.state(at: time) == .onBattery ? 0 : 0.25
        return ((11.1 + 1.5 * day.charge(at: time) + lift) * 1000).rounded() / 1000
    }

    /// The charge cycles: the hour's count, less those completed since. A cycle is the whole of the battery used up,
    /// over more than one day here: three days in five complete one, about what the days' use adds up to, and the
    /// count rises as the Mac is plugged in.
    static func cycles(secondsBeforeNow seconds: Int) -> Int {
        let (day, time) = moment(seconds)
        let daysUsed = time < day.plugged ? index(seconds) : index(seconds) + 1
        return SampleVitals.batteryCycles + HistoryShape.floorDivide(3 * daysUsed, 5)
    }

    /// The system's estimate of the time left in whole minutes, only while the Mac runs on its battery.
    static func timeToEmpty(secondsBeforeNow seconds: Int) -> Observed<Double> {
        let (day, time) = moment(seconds)
        guard day.state(at: time) == .onBattery else { return .unknown(.notReported) }
        return .known((day.charge(at: time) / day.drain * 60).rounded() * 60)
    }

    /// The system's estimate of the time until full in whole minutes, only while the battery charges.
    static func timeToFull(secondsBeforeNow seconds: Int) -> Observed<Double> {
        let (day, time) = moment(seconds)
        guard day.state(at: time) == .charging else { return .unknown(.notReported) }
        return .known(((1 - day.charge(at: time)) / BatteryDay.chargeRate * 60).rounded() * 60)
    }

    /// Where the Mac takes its power from: its battery while it runs down, the charger otherwise.
    static func supply(secondsBeforeNow seconds: Int) -> PowerSupply {
        state(secondsBeforeNow: seconds) == .onBattery ? .battery : .external
    }
}
