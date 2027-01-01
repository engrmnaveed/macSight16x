// SPDX-License-Identifier: Apache-2.0

@testable import SightStore
import Testing

/// What Sight's own runs say the time is, and the two bounds that rest on it, over lives made up by chance (store.md
/// §15.11). Everything here is in days.
struct FlowRunTimesTests {
    // MARK: - One by one

    /// Some runs of one provider, the time of a day's work, and the time that they vouch for.
    struct Runs: Sendable, CustomTestStringConvertible {
        let runs: [ClosedRange<Double>]
        var other: [ClosedRange<Double>] = []
        let time: Double
        let vouched: Double?

        var testDescription: String {
            "\(runs), \(other) at \(time)"
        }
    }

    @Test(arguments: [
        Runs(runs: [], time: 100, vouched: nil),
        // One that began just four weeks ago, and just less.
        Runs(runs: [72 ... 72.5], time: 100, vouched: 72.5), Runs(runs: [72.1 ... 72.5], time: 100, vouched: nil),
        // It goes on through one that began eight days after another at the most, and as near as that to the time.
        Runs(runs: [60 ... 61, 69 ... 70, 78 ... 92], time: 100, vouched: 100),
        Runs(runs: [60 ... 61, 69 ... 70, 78 ... 91.9], time: 100, vouched: 91.9),
        Runs(runs: [60 ... 61, 69 ... 70, 78.1 ... 92], time: 100, vouched: 70),
        Runs(runs: [60 ... 61, 73 ... 74, 90 ... 92], time: 100, vouched: 61),
        // One run that lasted long says that all of it passed.
        Runs(runs: [10 ... 95], time: 100, vouched: 100), Runs(runs: [10 ... 80], time: 100, vouched: 80),
        // A clock far ahead is not believed while it has shown less than four weeks, and then it is.
        Runs(runs: [0 ... 10, 1000 ... 1027], time: 1027.9, vouched: 10),
        Runs(runs: [0 ... 10, 1000 ... 1028], time: 1028, vouched: 1028),
        // What it left behind says nothing of a later time, nor when it is wrong by as much again.
        Runs(runs: [0 ... 10, 1000 ... 1005, 16 ... 40], time: 40, vouched: 40),
        Runs(runs: [0 ... 10, 1000 ... 1005, 16 ... 40, 1041 ... 1042], time: 1042, vouched: 40),
        Runs(runs: [0 ... 10, 21 ... 22, 13 ... 14, 25 ... 26], time: 45, vouched: 14),
        // One behind says little until four weeks have passed since.
        Runs(runs: [60 ... 90, 0 ... 1, 92 ... 100], time: 100, vouched: 1),
        Runs(runs: [60 ... 90, 0 ... 1, 92 ... 120], time: 120, vouched: 120),
        // Of two providers the one that says more.
        Runs(runs: [0 ... 99], other: [0 ... 3], time: 100, vouched: 100),
        Runs(runs: [0 ... 3], other: [0 ... 50], time: 100, vouched: 50),
        Runs(runs: [], other: [0 ... 50], time: 100, vouched: 50),
    ])
    func `a time that the runs vouch for`(made: Runs) {
        var runs: [FlowRunTimes] = []
        for index in 0 ..< max(made.runs.count, made.other.count) {
            for (source, those) in [(Int64(1), made.runs), (0, made.other)] where index < those.count {
                runs.append(FlowRunTimes(those[index], source: source))
            }
        }
        let vouched = FlowRunTimes.vouchedTime(by: runs, at: made.time * 86400)
        #expect(vouched.map { ($0 / 86400 * 1000).rounded() / 1000 } == made.vouched)
    }

    /// Mix the two spells ahead and the return to the right time with runs eight days apart near the proof limit.
    /// For each of 10,368 histories on one or two providers, lose each row in turn and everything before it.
    @Test func `losing the earlier runs never makes deletion take more than the whole history would`() {
        let spans: [ClosedRange<Double>] = [0 ... 40, 340 ... 341, 41 ... 99, 471 ... 480, 488 ... 490, 500 ... 500]
        func reference(_ runs: [FlowRunTimes]) -> Double {
            FlowRetention.reference(after: 99 * 86400, at: 500 * 86400, isBegunAgain: false) { runs }
        }
        func check(_ runs: [FlowRunTimes]) {
            if runs.count < 4 {
                for span in spans {
                    for source in [Int64(0), 1] where source == 0 || !runs.isEmpty {
                        check(runs + [FlowRunTimes(span, source: source)])
                    }
                }
                return
            }
            let whole = reference(runs)
            for lost in runs.indices {
                let remaining = reference(Array(runs.dropFirst(lost + 1)))
                #expect(remaining <= whole, "lost run \(lost) of \(runs)")
            }
        }
        check([])
    }

    /// There a run is read until the next start, up to a day after the last work, and the first wrong day goes two days
    /// on from that.
    @Test(arguments: [1, 2, 9, 20])
    func `on a Mac that is always on a clock far ahead takes a day more than it is wrong for`(wrong: Int) {
        let right = FlowRunTimes(0 ... 41, source: 1)
        var reference = 40.0 * 86400
        for day in 41 ... 40 + wrong {
            let shown = Double(day + 365)
            reference = FlowRetention.reference(after: reference, at: shown * 86400, isBegunAgain: false) {
                [right, FlowRunTimes(406 ... shown, source: 1)]
            }
        }
        #expect(reference / 86400 - Double(40 + wrong) == Double(wrong + 1))
    }

    /// The runs of the one before it end, and for four weeks its own say nothing. After forty days of every day, Sight
    /// then runs after pauses of so many days.
    @Test(arguments: [
        (Array(repeating: 1, count: 40), 30), (Array(repeating: 2, count: 20), 30),
        (Array(repeating: 3, count: 14), 38), (Array(repeating: 6, count: 10), 46),
        (Array(repeating: 8, count: 10), 48), ([6, 6, 8, 7, 6, 8, 6, 7], 49),
    ] as [([Int], Double)])
    func `how old anything gets after another provider took over`(pauses: [Int], oldest: Double) {
        var runs = (0 ... 39).map { FlowRunTimes(Double($0) ... Double($0) + LivedRun.work, source: 0) }
        var (reference, day, ages) = ((39 + LivedRun.work) * 86400, 39, [Double]())
        var stored = Array(10 ... 39)
        for pause in pauses {
            day += pause
            let work = Double(day) + LivedRun.work
            runs.append(FlowRunTimes(Double(day) ... work, source: 1))
            stored.append(day)
            reference = FlowRetention.reference(after: reference, at: work * 86400, isBegunAgain: false) { runs }
            stored.removeAll { Double($0) + LivedRun.connection < reference / 86400 - 30 }
            ages.append(work - Double(stored[0]) - LivedRun.connection)
        }
        #expect(ages.max()?.rounded() == oldest)
    }

    // MARK: - By chance

    /// With a right clock a connection is gone after the first day's work past its thirty days, where Sight was never
    /// off for more than eight days since the latest run that began four weeks earlier. Where it was, it is gone after
    /// 56 days and the longest time it was off.
    @Test func `under a right clock how old anything gets follows from how Sight was used`() {
        var nearest = 0.0
        for seed in 0 ..< 400 {
            var random = SeededGenerator(state: UInt64(seed))
            var life = Life()
            for run in LivedRun.used(&random, until: 1500) {
                for day in run.days {
                    let before = life.reference
                    life.pass(day, of: run)
                    #expect(life.reference >= before, "seed \(seed), day \(day)")
                    // Nothing is older than the first day.
                    let oldest = min(30 - life.ahead(on: day), Double(day) + LivedRun.work)
                    let bound = life.longestAge(on: day)
                    #expect(oldest <= bound, "seed \(seed), day \(day)")
                    nearest = bound > 30 ? max(nearest, oldest / bound) : nearest
                }
            }
        }
        #expect(nearest > 0.95, "a bound that is far from what happens says little")
    }

    /// However wrong the clock is, ages are measured from two days too late at the most for each day on which it is
    /// ahead, less the days that have passed. So nothing goes earlier than that much before its time.
    @Test func `under a wrong clock each day takes two days at the most`() {
        var wrong = 0
        for seed in 0 ..< 1000 {
            var random = SeededGenerator(state: UInt64(1_000_000 + seed))
            var (life, allowed, last) = (Life(), 0.0, 0)
            for run in LivedRun.withFaults(LivedRun.used(&random, until: 400), &random) {
                for day in run.days {
                    let before = life.reference
                    life.pass(day, of: run)
                    #expect(life.reference >= before, "seed \(seed), day \(day)")
                    allowed = max(0, allowed - Double(day - last)) + (run.ahead > 0 ? 2 : 0)
                    #expect(life.ahead(on: day) <= allowed + 0.001, "seed \(seed), day \(day), \(run.ahead) ahead")
                    (last, wrong) = (day, wrong + (run.ahead == 0 ? 0 : 1))
                }
            }
        }
        #expect(wrong > 20000)
    }

    /// The runs of a life and the time its day's work measures ages from, without a store.
    private struct Life {
        private(set) var reference: Double = -.infinity
        private var runs: [FlowRunTimes] = []

        mutating func pass(_ day: Int, of run: LivedRun) {
            let shown = Double(day + run.ahead)
            let work = shown + LivedRun.work
            if day == run.days.lowerBound {
                runs.append(FlowRunTimes(shown ... work, source: 1))
            } else {
                runs[runs.count - 1] = FlowRunTimes(Double(run.days.lowerBound + run.ahead) ... work, source: 1)
            }
            let last = reference == -.infinity ? nil : reference
            reference = FlowRetention.reference(after: last, at: work * 86400, isBegunAgain: false) { runs }
        }

        /// How many days later than the right time of the day's work ages are measured from.
        func ahead(on day: Int) -> Double {
            reference / 86400 - Double(day) - LivedRun.work
        }

        /// How old a connection can be after the day's work, by what store.md says of it.
        func longestAge(on day: Int) -> Double {
            let since = (Double(day) + LivedRun.work - 28) * 86400
            guard let first = runs.lastIndex(where: { $0.started <= since }) else { return 30 }
            let off = zip(runs[first...], runs[first...].dropFirst()).map { $1.started - $0.readThrough }
            let longest = (off.max() ?? 0) / 86400
            return longest <= 8 ? 30 : 56 + longest
        }
    }
}

private extension FlowRunTimes {
    /// One from its times in days.
    init(_ days: ClosedRange<Double>, source: Int64) {
        self.init(source: source, started: days.lowerBound * 86400, readThrough: days.upperBound * 86400)
    }
}
