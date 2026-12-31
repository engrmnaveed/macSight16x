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
        _ change: (inout ForkWatchCounts) -> Void = { _ in }
    ) -> WatchReading {
        var counts = ForkWatchCounts()
        change(&counts)
        return WatchReading(moment: began.addingTimeInterval(seconds), counts: counts, limited: limited.flatMap {
            ObservationGap(
                from: began.addingTimeInterval($0.from), to: began.addingTimeInterval($0.to), reason: .watchLimited
            )
        })
    }

    /// What a run of ten minutes comes to in which 1,200 commands cost 280 reads each and all was seen, but for the
    /// change.
    private static func figures(
        limited: (from: Double, to: Double)? = nil,
        made: Int = 1200,
        seen: Int = 1200,
        _ change: (inout ForkWatchCounts) -> Void = { _ in }
    ) -> PaceFigures {
        let after = reading(after: 620, limited: limited) { counts in
            counts.rounds = 20000
            counts.reads = 76000
            change(&counts)
        }
        return PaceFigures(from: reading(after: 0), to: after, perRound: 13, made: made, seen: seen)
    }

    // MARK: The figures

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
        let found = PaceFigures(from: before, to: after, perRound: 13, made: 10, seen: 9)
        #expect(found.pollsPutOff == 2)
        #expect(found.noticesHeldBack == 1)
        #expect(found.childrenLeftToLooks == 4)
        #expect(found.spent == 900 + 200 * 13)
        #expect(found.spentPerCommand == 350)
        #expect(PaceFigures(from: before, to: after, perRound: 13, made: 0, seen: 0).spentPerCommand == nil)
    }

    /// The status keeps the latest span for good, so one from before the run can still be there at its end.
    @Test func `a span counts when it reaches into the run`() {
        #expect(Self.figures().limited == nil)
        #expect(Self.figures(limited: (-20, -0.5)).limited == nil)
        #expect(Self.figures(limited: (-20, 3)).limited == PaceFigures.Span(from: .zero, to: .seconds(3)))
        #expect(Self.figures(limited: (8.5, 8.5)).limited == PaceFigures.Span(from: .seconds(8.5), to: .seconds(8.5)))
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

    @Test func `the last line and the status say whether all of it held, and whether it was a trial`() {
        func end(_ pace: LabPace, _ parts: [(PaceFigures, [Double?])]) -> (line: String, status: Int32) {
            LabPace.conclusion(of: parts.map { figures, loads in
                (pace, LabPace.Outcome(figures: figures, loads: loads, budget: .proposed))
            })
        }
        let good = Self.figures()
        let limited = Self.figures(limited: (9, 600))
        #expect(end(Self.ordinary, [(good, [3.9, 1]), (good, [1, 1])]) == ("Holds in all.", 0))
        for loads in [[4, 1], [1, 4], [nil, 1]] as [[Double?]] {
            let trial = end(Self.ordinary, [(good, [1, 1]), (good, loads)])
            #expect(trial.status == 0 && trial.line.contains("TRIAL"))
        }
        let short = LabPace(interval: .seconds(1), seconds: 599)
        #expect(end(short, [(good, [1, 1])]).line.contains("TRIAL"))
        #expect(end(Self.ordinary, [(good, [1, 1]), (limited, [1, 1])]).status == 1)
        #expect(end(Self.over, [(limited, [90, 90]), (limited, [90, 90])]) == ("Holds in all.", 0))
        #expect(end(Self.over, [(limited, [1, 1]), (good, [1, 1])]).status == 1)
    }

    @Test func `the report has each figure beside its bound`() {
        let outcome = LabPace.Outcome(figures: Self.figures(), loads: [1, 2], budget: .proposed)
        let ordinary = Self.ordinary.lines(outcome).joined(separator: "\n")
        #expect(ordinary.contains("## 2 commands a second for 600 s, a look every 1 s"))
        #expect(ordinary.contains("The watch spent 560 reads a second, a round counted as 13."))
        #expect(ordinary.contains("| The watch at its limit | never | never |"))
        #expect(ordinary.contains("| Reads a command | 280.0 | at most 400.0 |"))
        #expect(ordinary.hasSuffix("\nHolds."))
        let over = Self.over.lines(outcome).joined(separator: "\n")
        #expect(over.contains("| The watch at its limit | never | has to come |"))
        #expect(over.contains("| Polls put off | 0 | not judged |"))
        #expect(over.contains("DOES NOT HOLD:"))
    }

    // MARK: What is run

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
