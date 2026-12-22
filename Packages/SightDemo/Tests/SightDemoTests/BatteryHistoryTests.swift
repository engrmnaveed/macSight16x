// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightDemo
import SightVitals
import Testing

struct BatteryHistoryTests {
    /// The seconds before "now" of a clock time on the sample day, or on an earlier day.
    static func seconds(_ hour: Int, _ minute: Int, daysBefore: Int = 0) -> Int {
        SampleDay.now - SampleDay.at(hour, minute) + daysBefore * 86400
    }

    @Test func `the sample day's morning meets the hour: off the charger at 08:39, 94% at 09:02, six hours left`() {
        let day = BatteryHistory.day(0)
        #expect(day.unplugged == SampleDay.at(8, 39))
        #expect(BatteryHistory.state(secondsBeforeNow: Self.seconds(8, 38)) == .full)
        #expect(BatteryHistory.state(secondsBeforeNow: Self.seconds(8, 39)) == .onBattery)
        #expect(BatteryHistory.charge(secondsBeforeNow: Self.seconds(8, 38)) == 1)
        // The hour's first value of each, which the model begins from.
        #expect(BatteryHistory.charge(secondsBeforeNow: 3600) == 0.94)
        #expect(BatteryHistory.timeToEmpty(secondsBeforeNow: 3600) == .known(22620))
        #expect(abs(22620 - 22560) / 22560 < 0.003)
        #expect(BatteryHistory.supply(secondsBeforeNow: 3600) == .battery)
    }

    @Test func `every day runs down on the battery, charges, and ends full, so each stands alone`() {
        for index in -31 ... 0 {
            let day = BatteryHistory.day(index)
            #expect(day.unplugged > SampleDay.at(8, 0) && day.unplugged < SampleDay.at(12, 0), "day \(index)")
            #expect(day.unplugged < day.plugged && day.plugged < day.full, "day \(index)")
            #expect(day.full < 86400 - 3600, "day \(index)")
            #expect(day.low >= 0.25 && day.low <= 0.7)
            #expect(day.drain >= 0.08 && day.drain <= 0.17)
            #expect(day.charge(at: 0) == 1 && day.charge(at: 86399) == 1)
            #expect(day.state(at: 0) == .full && day.state(at: 86399) == .full)
            // The charge is whole from end to end: it falls while on the battery and rises while charging.
            var previous = (charge: day.charge(at: 0), state: day.state(at: 0))
            for time in stride(from: 60, to: 86400, by: 60) {
                let charge = day.charge(at: time)
                let state = day.state(at: time)
                switch state {
                case .onBattery where previous.state == .onBattery:
                    #expect(charge <= previous.charge, "day \(index) at \(time)")
                case .charging where previous.state == .charging:
                    #expect(charge >= previous.charge, "day \(index) at \(time)")
                case .full, .notCharging:
                    #expect(charge == 1)
                default:
                    // The turn, from running down to charging, is where it is lowest, and the other turns are at full.
                    #expect(charge >= day.low - 0.001)
                }
                previous = (charge, state)
            }
            // It is on the battery at the low point and plugged in at it.
            #expect(abs(day.charge(at: day.plugged) - day.low) < 0.01)
        }
    }

    @Test func `a working day runs down further and faster than a day at the weekend`() {
        let weekdays = (-31 ... -1).filter { !HistoryShape.isWeekend($0) }.map { BatteryHistory.day($0) }
        let weekends = (-31 ... -1).filter { HistoryShape.isWeekend($0) }.map { BatteryHistory.day($0) }
        #expect(weekdays.count == 22 && weekends.count == 9)
        #expect(weekdays.allSatisfy { $0.low <= 0.45 && $0.drain >= 0.14 })
        #expect(weekends.allSatisfy { $0.low >= 0.55 && $0.drain <= 0.10 })
    }

    @Test func `the time left is known only on the battery and the time to full only while charging`() {
        let day = BatteryHistory.day(-1)
        let dayStart = -86400
        for time in stride(from: 0, to: 86400, by: 300) {
            let seconds = SampleDay.now - (dayStart + time)
            let state = day.state(at: time)
            let left = BatteryHistory.timeToEmpty(secondsBeforeNow: seconds)
            let full = BatteryHistory.timeToFull(secondsBeforeNow: seconds)
            #expect(BatteryHistory.state(secondsBeforeNow: seconds) == state)
            #expect((left != .unknown(.notReported)) == (state == .onBattery))
            #expect((full != .unknown(.notReported)) == (state == .charging))
            #expect(BatteryHistory.supply(secondsBeforeNow: seconds) == (state == .onBattery ? .battery : .external))
            for estimate in [left, full] {
                if case let .known(value) = estimate {
                    #expect(value >= 0 && value.truncatingRemainder(dividingBy: 60) == 0)
                }
            }
        }
    }

    @Test func `the voltage follows the charge, is higher on the charger, and meets the hour`() {
        #expect(BatteryHistory.voltage(secondsBeforeNow: 3601) == 12.514)
        #expect(SampleVitals.batteryVoltage.value(secondsBeforeNow: 0) == 12.27)
        // The hour's own ripple is at most 8 mV.
        #expect(abs(SampleVitals.batteryVoltage.value(secondsBeforeNow: 3600) - 12.514) < 0.009)
        // Full on the charger, and just off it.
        #expect(BatteryHistory.voltage(secondsBeforeNow: Self.seconds(8, 38)) == 12.85)
        #expect(BatteryHistory.voltage(secondsBeforeNow: Self.seconds(8, 39)) == 12.6)
        for seconds in stride(from: 3601, to: 31 * 86400, by: 900) {
            #expect((11.4 ... 12.85).contains(BatteryHistory.voltage(secondsBeforeNow: seconds)))
        }
    }

    @Test func `the cycles never fall, meet the hour's count, and are about what the days used`() {
        var later = SampleVitals.batteryCycles
        for seconds in stride(from: 3601, to: 31 * 86400, by: 60) {
            let cycles = BatteryHistory.cycles(secondsBeforeNow: seconds)
            #expect(cycles == later || cycles == later - 1)
            // A cycle is completed as the Mac is plugged in, never while it sits on the charger or runs down.
            if cycles < later {
                #expect(BatteryHistory.state(secondsBeforeNow: seconds) == .onBattery)
                #expect(BatteryHistory.state(secondsBeforeNow: seconds - 60) == .charging)
            }
            later = cycles
        }
        #expect(BatteryHistory.cycles(secondsBeforeNow: 3601) == SampleVitals.batteryCycles)
        let used = (-31 ... -1).reduce(0) { $0 + 1 - BatteryHistory.day($1).low }
        let counted = SampleVitals.batteryCycles - BatteryHistory.cycles(secondsBeforeNow: 31 * 86400)
        #expect(abs(Double(counted) - used) < 2, "\(counted) cycles for \(used) batteries used")
    }

    @Test func `the sample hour's battery is unchanged: on the battery all hour, and no time to full`() {
        let source = SampleVitals.battery()
        let state = source.series.first { $0.id.name == BatteryMetric.state }
        let full = source.series.first { $0.id.name == BatteryMetric.timeToFull }
        for seconds in 0 ... 3600 {
            #expect(state?.reading(seconds) == .known(Double(BatteryState.onBattery.rawValue)))
            #expect(full?.reading(seconds) == .unknown(.notReported))
        }
        // The earlier model is the series' own and is only used before the hour.
        #expect(state?.earlier != nil)
        #expect(full?.earlier?(3601) == .unknown(.notReported))
    }
}
