// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightSampling
import Testing
@testable import TrafficLab

/// What `pace` makes of what the provider's status says, on made-up values, and what it says in the end.
struct LabPaceTests {
    private static let began = Date(timeIntervalSince1970: 1_800_000_000)
    private static let ordinary = LabPace(interval: .seconds(1))
    private static let over = LabPace(rate: .overTheBudget, interval: .seconds(1))

    /// A status some seconds into a run.
    private static func reading(
        after seconds: Double,
        limited: (from: Double, to: Double)? = nil,
        reason: GapReason = .watchLimited,
        _ change: (inout ForkWatchCounts) -> Void = { _ in }
    ) -> WatchReading {
        var counts = ForkWatchCounts()
        change(&counts)
        return WatchReading(moment: began.addingTimeInterval(seconds), counts: counts, limited: limited.flatMap {
            ObservationGap(
                from: began.addingTimeInterval($0.from), to: began.addingTimeInterval($0.to), reason: reason
            )
        })
    }

    /// What a run of ten minutes comes to in which 1,200 commands cost 280 reads each and all was seen, but for the
    /// change.
    private static func figures(
        limited: (from: Double, to: Double)? = nil,
        reason: GapReason = .watchLimited,
        made: Int = 1200,
        seen: Int = 1200,
        _ change: (inout ForkWatchCounts) -> Void = { _ in }
    ) -> PaceFigures {
        let after = reading(after: 620, limited: limited, reason: reason) { counts in
            counts.rounds = 20000
            counts.reads = 76000
            change(&counts)
        }
        let workEnd = WatchReading(moment: began.addingTimeInterval(600), counts: after.counts, limited: nil)
        let work = PaceWork(after: reading(after: -1), seconds: 600)
        return PaceFigures(work: work, workEnd: workEnd, to: after, perRound: 13, made: made, seen: seen)
    }

    // MARK: The figures

    @Test func `each planned number needs its own completed answer after the full hold`() {
        var ledger = LabLedgerTests.ledger()
        ledger.commandDeadline = .seconds(7)
        ledger.take(planned: Self.ordinary.orders.prefix(7).flatMap(\.connections))
        var timedOut = LabLedgerTests.served(4, .first, from: 4, to: 4.2)
        timedOut.completed = false
        ledger.take(served: [
            LabLedgerTests.served(1, .first, from: 1, to: 1.2),
            LabLedgerTests.served(1, .first, from: 1.5, to: 1.7),
            LabLedgerTests.served(2, .first, from: 2, to: 2),
            LabLedgerTests.served(3, .first, from: 3, to: 3.179),
            timedOut,
            LabLedgerTests.served(5, .beside, from: 5, to: 5.2),
            LabLedgerTests.served(6, .first, from: 6, to: 26),
            LabLedgerTests.served(7, .first, from: 7, to: 7.2),
        ])
        ledger.settle(before: LabLedgerTests.end)
        #expect(ledger.findings.made == 1)
    }

    @Test func `what was there before the run is no part of its figures`() {
        let before = Self.reading(after: 0) { counts in
            counts.rounds = 100
            counts.reads = 1000
            counts.pollsPutOff = 7
            counts.noticesHeldBack = 5
            counts.childrenLeftToPass = 3
        }
        let after = Self.reading(after: 30) { counts in
            counts.rounds = 300
            counts.reads = 1900
            counts.pollsPutOff = 9
            counts.noticesHeldBack = 6
            counts.childrenLeftToPass = 7
        }
        let work = PaceWork(after: before, seconds: 29)
        let found = PaceFigures(work: work, workEnd: after, to: after, perRound: 13, made: 10, seen: 9)
        #expect(found.pollsPutOff == 2)
        #expect(found.noticesHeldBack == 1)
        #expect(found.childrenLeftToLooks == 4)
        #expect(found.spent == 900 + 200 * 13)
        #expect(found.spentPerCommand == 350)
        #expect(Self.figures(made: 0, seen: 0).spentPerCommand == nil)
    }

    @Test func `a read in the wait cannot stand in for work or hide an earlier sign`() {
        let before = Self.reading(after: 0) { $0.rounds = 2; $0.reads = 7 }
        let workEnd = Self.reading(after: 21, limited: (10, 11)) { $0.rounds = 2; $0.reads = 7 }
        let after = Self.reading(after: 90, limited: (80, 81)) { $0.rounds = 3; $0.reads = 8 }
        let work = PaceWork(after: before, seconds: 20)
        let found = PaceFigures(work: work, workEnd: workEnd, to: after, perRound: 13, made: 40, seen: 40)
        #expect(!found.readDuringWork)
        #expect(found.limited == PaceFigures.Span(from: .seconds(9), to: .seconds(10)))
        #expect(found.spent == 14)
    }

    @Test func `only a watch span that began during the work counts`() {
        #expect(Self.figures().limited == nil)
        for point in [-1, 600, 610, 621] {
            let found = Self.figures(limited: (Double(point), Double(point)), made: 4800)
            #expect(found.limited == nil)
            #expect(!Self.over.broken(found).isEmpty)
        }
        #expect(Self.figures(limited: (-20, 3)).limited == nil)
        #expect(Self.figures(limited: (10, 621)).limited == nil)
        #expect(Self.figures(limited: (10, 10), reason: .lookLimited).limited == nil)
        #expect(Self.figures(limited: (0, 610)).limited == PaceFigures.Span(from: .zero, to: .seconds(610)))
        #expect(Self.figures(limited: (8.5, 8.5)).limited == PaceFigures.Span(from: .seconds(8.5), to: .seconds(8.5)))
    }

    @Test func `the status tells of the watch and the looks at different times`() {
        let core = SamplingCore(
            configuration: SamplingConfiguration(personUserID: 1, connectionIDBase: UUID()),
            time: StreamTime(base: Self.began, origin: .zero)
        )
        var status = core.status(at: .seconds(30), isOn: true, looksCompleted: 3)
        status.lookLimited = Self.reading(after: 30, limited: (3, 6), reason: .lookLimited).limited
        status.watchLimited = Self.reading(after: 30, limited: (10, 12)).limited
        #expect(WatchReading(status).limited == status.watchLimited)
        status.watchLimited = nil
        #expect(WatchReading(status).limited == nil)
    }

    // MARK: The verdict

    @Test func `an ordinary pace holds when every figure is within its bound`() {
        #expect(Self.ordinary.broken(Self.figures()).isEmpty)
        #expect(Self.ordinary.broken(Self.figures(seen: 1188)).isEmpty)
        #expect(Self.ordinary.broken(Self.figures { $0.reads = 220_000 }).isEmpty, "400 a command")
    }

    @Test(arguments: [
        (figures(limited: (8, 8)), "The watch at its limit: from 8.0 s to 8.0 s. The bound: never."),
        (figures { $0.pollsPutOff = 1 }, "Polls put off: 1. The bound: 0."),
        (figures { $0.noticesHeldBack = 1 }, "Times that notices were held back: 1. The bound: 0."),
        (figures { $0.childrenLeftToPass = 1 }, "New programs left to the looks: 1. The bound: 0."),
        (figures(seen: 1187), "Connections seen: 1187 of 1200, 1200 of them made. The bound: at least 1188."),
        (figures { $0.reads = 220_200 }, "Reads a command: 400.2. The bound: at most 400.0."),
        (figures { $0.reads = 220_001 }, "Reads a command: 480001 / 1200. The bound: at most 400.0."),
    ])
    func `one figure outside its bound breaks an ordinary pace`(found: PaceFigures, why: String) {
        #expect(Self.ordinary.broken(found) == [why])
    }

    @Test func `a run in which nothing was made breaks it`() {
        let broken = Self.ordinary.broken(Self.figures(made: 0, seen: 0))
        #expect(broken.count == 2)
        #expect(broken.last == "Reads a command: not known. The bound: at most 400.0.")
    }

    /// Over the budget the sign has to come, and the other figures are what being over it does.
    @Test func `eight commands a second hold when the sign comes, and only then`() {
        #expect(Self.over.broken(Self.figures(limited: (9, 600), seen: 10) { $0.pollsPutOff = 5000 }).isEmpty)
        let without = "The watch at its limit: never. The bound: has to come."
        #expect(Self.over.broken(Self.figures()) == [without])
        #expect(Self.over.broken(Self.figures { $0.pollsPutOff = 5000 }) == [without])
    }

    @Test(arguments: [(600, 1200, 1188), (20, 40, 40), (100, 200, 198), (1, 2, 2)])
    func `the bound of what is seen goes with the length`(seconds: Int, commands: Int, fewest: Int) {
        let pace = LabPace(interval: .seconds(5), seconds: seconds)
        #expect(pace.commands == commands)
        #expect(pace.broken(Self.figures(made: commands, seen: fewest) { $0.reads = 0; $0.rounds = 1 }).isEmpty)
        #expect(
            pace.broken(Self.figures(made: commands, seen: fewest - 1) { $0.reads = 0; $0.rounds = 1 })
                == ["Connections seen: \(fewest - 1) of \(commands), \(commands) of them made. "
                    + "The bound: at least \(fewest)."]
        )
    }

    // MARK: The end

    private func end(
        _ pace: LabPace,
        _ first: PaceFigures,
        _ last: PaceFigures,
        loads: [Double?] = [3.9, 1]
    ) -> (line: String, status: Int32) {
        let parts = LabPace.both(pace.rate, seconds: pace.seconds)
        return LabPace.conclusion(of: [
            (parts[0], LabPace.Outcome(figures: first, loads: loads, budget: .proposed)),
            (parts[1], LabPace.Outcome(figures: last, loads: [1, 1], budget: .proposed)),
        ])
    }

    @Test func `partial work and a watch that read nothing give no verdict`() {
        let fast = LabPace(rate: .overTheBudget, interval: .seconds(1), seconds: 20)
        let full = Self.figures(limited: (11, 11), made: 160, seen: 0)
        #expect(end(fast, full, full).status == 0)
        for count in [96, 0] {
            let partial = Self.figures(limited: (11, 11), made: count, seen: count)
            #expect(end(fast, partial, full).status == 3)
            #expect(end(fast, full, partial).status == 3)
        }
        let partial = Self.figures(made: 1188, seen: 1188)
        #expect(end(Self.ordinary, partial, Self.figures()).status == 3)
        let idle = Self.figures { $0 = ForkWatchCounts() }
        #expect(end(Self.ordinary, idle, idle).status == 3)
        let sign = Self.figures(limited: (11, 11), made: 160, seen: 0) { $0.reads = 0 }
        #expect(end(fast, full, sign).status == 3)
        let noRound = Self.figures { $0.rounds = 0 }
        #expect(end(Self.ordinary, noRound, Self.figures()).status == 3)
        let outcome = LabPace.Outcome(figures: partial, loads: [1, 1], budget: .proposed)
        #expect(Self.ordinary.lines(outcome).contains { $0.contains("1188 of 1200 commands") })
    }

    @Test func `a late answer does not undo a timeout`() {
        let parts = LabPace.both(.ordinary, seconds: 600)
        let good = LabPace.Outcome(figures: Self.figures(), loads: [1, 1], budget: .proposed)
        let late = LabPace.Outcome(
            figures: good.figures, loads: [4, 1], budget: .proposed, timeouts: ["Timed out waiting for answers."]
        )
        #expect(parts[0].lines(late).contains("Timed out waiting for answers."))
        let result = LabPace.conclusion(of: [(parts[0], late), (parts[1], good)])
        #expect(result.status == 3 && result.line.contains("NO VERDICT") && result.line.contains("TRIAL"))
        #expect(LabPace.conclusion(of: [(parts[0], good)]).status == 3)
    }

    @Test(arguments: [LabPace.Rate.ordinary, .overTheBudget])
    func `both parts must hold at either speed and trials keep their status`(rate: LabPace.Rate) {
        for seconds in [599, 600] {
            let pace = LabPace(rate: rate, interval: .seconds(1), seconds: seconds)
            let limited = Self.figures(limited: (11, 11), made: pace.commands, seen: pace.commands)
            let clear = Self.figures(made: pace.commands, seen: pace.commands)
            let (good, bad) = rate == .ordinary ? (clear, limited) : (limited, clear)
            for loads in [[3.9, 1], [4, 1], [1, 4], [nil, 1], [90, 90]] as [[Double?]] {
                let trial = seconds < 600 || loads != [3.9, 1]
                let pass = end(pace, good, good, loads: loads)
                #expect(pass.status == 0)
                #expect(pass.line.contains("TRIAL") == trial)
                for failure in [end(pace, bad, good, loads: loads), end(pace, good, bad, loads: loads)] {
                    #expect(failure.status == 1)
                    #expect(failure.line.contains("TRIAL") == trial)
                }
            }
        }
    }

    @Test func `the report has each figure beside its bound`() {
        let outcome = LabPace.Outcome(figures: Self.figures(), loads: [1, 2], budget: .proposed)
        let ordinary = Self.ordinary.lines(outcome).joined(separator: "\n")
        #expect(ordinary.contains("## 2 commands a second for 600 s, a look every 1 s"))
        #expect(ordinary.contains("The watch spent 560 reads a second, a round counted as 13."))
        #expect(ordinary.contains("| The watch at its limit | never | never |"))
        #expect(ordinary.contains("| Reads a command | 280.0 | at most 400.0 |"))
        #expect(ordinary.hasSuffix("\nHolds."))
        let fast = LabPace.Outcome(figures: Self.figures(made: 4800), loads: [1, 2], budget: .proposed)
        let over = Self.over.lines(fast).joined(separator: "\n")
        #expect(over.contains("| The watch at its limit | never | has to come |"))
        #expect(over.contains("| Polls put off | 0 | not judged |"))
        #expect(over.contains("DOES NOT HOLD:"))
    }
}

extension LabPaceTests {
    @Test func `a late start reading cannot lose the first command or its sign`() {
        let work = PaceWork(after: Self.reading(after: -1), seconds: 600)
        let late = Self.reading(after: 0.002, limited: (0.001, 0.001)) { $0.rounds = 1; $0.reads = 3 }
        #expect(work.start.addingTimeInterval(0.002) == late.moment)
        let last = Self.reading(after: 620, limited: (0.001, 0.001)) {
            $0.rounds = late.counts.rounds + 19999
            $0.reads = late.counts.reads + 219_998
        }
        let workEnd = WatchReading(moment: work.end, counts: last.counts, limited: late.limited)
        let found = PaceFigures(work: work, workEnd: workEnd, to: last, perRound: 13, made: 1200, seen: 1200)
        #expect(found.spent == 480_001)
        #expect((found.spentPerCommand ?? 0) > 400)
        #expect(found.limited != nil)
        #expect(end(Self.ordinary, found, found).status == 1)
    }

    @Test func `a late end reading cannot admit a sign after the deadline`() {
        let work = PaceWork(after: Self.reading(after: -1), seconds: 600)
        let late = Self.reading(after: 600.002, limited: (600.001, 600.001)) { $0.rounds = 1; $0.reads = 3 }
        let last = WatchReading(moment: Self.began.addingTimeInterval(620), counts: late.counts, limited: late.limited)
        let found = PaceFigures(work: work, workEnd: late, to: last, perRound: 13, made: 4800, seen: 4800)
        #expect(found.limited == nil)
        #expect(end(Self.over, found, found).status == 1)
    }
}

// MARK: - What is run

extension LabPaceTests {
    /// The commands come at the rate, or a little faster, and begin evenly over the time between two of them: at the
    /// same moment after a look, or on the same slot of the polls, none would show what the others do.
    @Test(arguments: [LabPace.Rate.ordinary, .overTheBudget])
    func `the commands keep the pace, and begin at every moment between two looks`(rate: LabPace.Rate) {
        for pace in LabPace.both(rate, seconds: 60) {
            let orders = pace.orders
            let step = Duration.seconds(1) / rate.rawValue
            #expect(orders.count == 60 * rate.rawValue)
            #expect(orders.map(\.first) == Array(1 ... orders.count))
            #expect(orders.allSatisfy { $0.owner == .first && $0.maker == .command && $0.hold == 180 })
            let apart = zip(orders.dropFirst(), orders).map { $0.due - $1.due }
            #expect(apart.allSatisfy { step * 97 / 100 ... step ~= $0 })
            #expect(orders.last.map { $0.due < .seconds(60) } == true)
            var tenths = [Int](repeating: 0, count: 10)
            for order in orders {
                tenths[Int((order.due / step).truncatingRemainder(dividingBy: 1) * 10)] += 1
            }
            #expect(tenths.allSatisfy { abs($0 - orders.count / 10) <= 1 })
        }
        #expect(LabPace.both(rate, seconds: 60).map(\.interval) == [.seconds(1), .seconds(5)])
    }

    @Test func `the command is read`() {
        #expect(LabCommand(["pace"]) == .pace(isOverTheBudget: false, seconds: 600))
        #expect(LabCommand(["pace", "--seconds", "20"]) == .pace(isOverTheBudget: false, seconds: 20))
        #expect(LabCommand(["pace", "--eight-a-second"]) == .pace(isOverTheBudget: true, seconds: 600))
        #expect(LabCommand(["pace", "--seconds", "5", "--eight-a-second"]) == .pace(isOverTheBudget: true, seconds: 5))
        for refused in [
            ["--seconds"], ["--seconds", "0"], ["--seconds", "3601"], ["--seconds", "x"], ["20"], ["--minutes", "1"],
            ["--seconds", "5", "--seconds", "5"], ["--eight-a-second", "--eight-a-second"],
        ] {
            #expect(LabCommand(["pace"] + refused) == nil)
        }
    }
}
