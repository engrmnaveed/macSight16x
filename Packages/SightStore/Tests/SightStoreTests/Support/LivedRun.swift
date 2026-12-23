// SPDX-License-Identifier: Apache-2.0

@testable import SightStore

/// One run of Sight in a made-up life: the days it lasted, and how many days ahead of the right time its clock was all
/// the while, or behind it where that is below 0.
struct LivedRun: Equatable {
    var days: ClosedRange<Int>
    var ahead = 0

    /// When in its day a day's connection is made and ends, in seconds, and when its work is done, in days.
    static let made = 3000.0
    static let connection = made / 86400
    static let work = 0.875

    /// Runs of a day each.
    static func each(_ days: some Sequence<Int>, ahead: Int = 0) -> [LivedRun] {
        days.map { LivedRun(days: $0 ... $0, ahead: ahead) }
    }

    // MARK: - By chance

    /// How a Mac might be used, up to a day: every day or every so many for a while, now and then for weeks in one run,
    /// and off altogether for up to 400 days.
    static func used(_ random: inout SeededGenerator, until last: Int) -> [LivedRun] {
        var (runs, day) = ([LivedRun](), 0)
        while day < last {
            let every = Int.random(in: 0 ..< 5, using: &random) < 2 ? 1 : Int.random(in: 2 ... 60, using: &random)
            for _ in 0 ..< Int.random(in: 1 ... 40, using: &random) where day < last {
                let isShort = Int.random(in: 0 ..< 10, using: &random) < 7
                let length = isShort ? 1 : Int.random(in: 1 ... 25, using: &random)
                runs.append(LivedRun(days: day ... day + length - 1))
                day += max(every, length)
            }
            if Int.random(in: 0 ..< 5, using: &random) < 2 {
                day += Int.random(in: 2 ... 400, using: &random)
            }
        }
        return runs
    }

    /// The same days with a clock that goes wrong now and then, for 1 to 27 days on which Sight runs: ahead or behind
    /// by 9 days to eleven years, and set to something else again in the middle of it. It is right again before it has
    /// shown two days four weeks apart. Sight is started afresh on each of those days.
    static func withFaults(_ runs: [LivedRun], _ random: inout SeededGenerator) -> [LivedRun] {
        var fault = Fault(&random)
        var lived: [LivedRun] = []
        for run in runs {
            for day in run.days {
                fault.pass(to: day, &random)
                if let last = lived.last, fault.ahead == 0, last.ahead == 0, day > run.days.lowerBound {
                    lived[lived.count - 1].days = last.days.lowerBound ... day
                } else {
                    lived.append(LivedRun(days: day ... day, ahead: fault.ahead))
                }
            }
        }
        return lived
    }

    /// A clock's faults, day by day.
    private struct Fault {
        var ahead = 0
        /// How many more days it stays right, or wrong.
        private var left: Int
        /// The earliest day it has shown since it went wrong.
        private var earliest = 0

        init(_ random: inout SeededGenerator) {
            left = Int.random(in: 1 ... 60, using: &random)
        }

        mutating func pass(to day: Int, _ random: inout SeededGenerator) {
            left -= 1
            if ahead == 0 {
                guard left < 0 else { return }
                left = Int.random(in: 0 ... 26, using: &random)
                ahead = Int.random(in: 9 ... 4000, using: &random) * (Bool.random(using: &random) ? 1 : -1)
                earliest = day + ahead
                return
            }
            if Int.random(in: 0 ..< 3, using: &random) == 0 {
                ahead += Int.random(in: -40 ... 40, using: &random)
            }
            earliest = min(earliest, day + ahead)
            if left < 0 || 0 ... 8 ~= ahead || (ahead > 0 && day + ahead - earliest > 27) {
                ahead = 0
                left = Int.random(in: 0 ... 50, using: &random)
            }
        }
    }
}
