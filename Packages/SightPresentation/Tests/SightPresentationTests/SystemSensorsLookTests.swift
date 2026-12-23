// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// What every row of the Sensors and GPU panels says second by second from the moment someone looks, at 4×, with the
/// sources read when the live ones are (`SensorReads`): a figure on its way is not read yet, a figure from before an
/// absence never stands as one of now, and "No reading" is said only of one that has not come in 31 seconds
/// (`UndocumentedFigure`).
@Suite(.timeLimit(.minutes(10)))
@MainActor
struct SystemSensorsLookTests {
    /// A figure of the two panels, whose value is another one every second, so that a value says when it was read.
    enum Row: Double, CaseIterable {
        case hottest = 60
        case ssd = 40
        case battery = 30
        case otherSensors = 50
        case firstFan = 2000
        case secondFan = 2100
        case gpu = 0.2
        case processor = 6
        case memory = 1
        case neuralEngine = 0.5

        static let temperatures: Set<Row> = [.hottest, .ssd, .battery, .otherSensors]
        static let powers: Set<Row> = [.processor, .memory, .neuralEngine]

        /// What it reads at a second from the start.
        func value(at second: Int) -> Double {
            rawValue * (1 + Double(second) / 1000)
        }

        /// What it reads at a time, for the world's sources, or `nil` in the seconds in which it gives nothing.
        func reading(missing: ClosedRange<Int>?) -> @Sendable (Date) -> Double? {
            { time in
                let second = Int(time.timeIntervalSince(History.base).rounded())
                return missing?.contains(second) == true ? nil : value(at: second)
            }
        }

        /// The row's figure in an overview.
        func metric(in overview: SystemOverview) -> VitalMetric? {
            let sensors = overview.sensors
            return switch self {
            case .hottest: sensors?.hottest.now
            case .ssd: sensors?.ssd
            case .battery: sensors?.battery
            case .otherSensors: sensors?.otherSensors
            case .firstFan: Self.speeds(in: sensors).first
            case .secondFan: Self.speeds(in: sensors).last
            case .gpu: overview.gpu?.usage.now
            case .processor: sensors?.power?.processor
            case .memory: sensors?.power?.memory
            case .neuralEngine: sensors?.power?.neuralEngine
            }
        }

        private static func speeds(in sensors: SystemSensorsPanel?) -> [VitalMetric] {
            guard case let .speeds(speeds) = sensors?.fans else { return [] }
            return speeds
        }
    }

    /// Sources whose every figure says when it was read, and which give nothing in some seconds.
    static func values(missing: ClosedRange<Int>? = nil) -> SystemValues {
        var values = SystemValues()
        values.hottest = Row.hottest.reading(missing: missing)
        values.ssdHeat = Row.ssd.reading(missing: missing)
        values.batteryHeat = Row.battery.reading(missing: missing)
        values.otherHeat = Row.otherSensors.reading(missing: missing)
        let fans = [Row.firstFan.reading(missing: missing), Row.secondFan.reading(missing: missing)]
        values.fanSpeeds = { time in fans.map { $0(time) } }
        values.gpu = Row.gpu.reading(missing: missing)
        values.processorPower = Row.processor.reading(missing: missing)
        values.memoryPower = Row.memory.reading(missing: missing)
        values.neuralPower = Row.neuralEngine.reading(missing: missing)
        return values
    }

    /// A world that has run with the window closed for ten seconds, and is now shown at 4×.
    static func shown(_ values: SystemValues, stopped: [MetricSourceID: TimeInterval] = [:]) async -> SystemWorld {
        var world = await SystemWorld.make(values: values)
        world.stopped = stopped
        await run(world, from: -10, through: 0)
        world.feed.setDepth(.detail)
        await world.show()
        return world
    }

    static func run(_ world: SystemWorld, from first: Int, through last: Int) async {
        for second in first ... last {
            await world.wakeup(at: TimeInterval(second))
        }
    }

    // MARK: - A look

    /// A look, and by hand the seconds of the reads it may show: each second in which a source gives a figure, from the
    /// one that stands when the look begins, if one does.
    struct Look: CustomTestStringConvertible {
        let testDescription: String

        /// How many seconds the window was hidden before it, from 42.5 seconds after the first look, or `nil` for the
        /// first look itself.
        let hiddenFor: Int?

        /// The temperatures' first two; then one every two seconds.
        let temperatures: [Int]

        /// The fans' and the GPU's first; then one every second from the look's first wakeup.
        let others: Int

        /// The parts' power's first; then one every five seconds.
        let power: Int

        var shownAt: Int {
            hiddenFor.map { 42 + $0 } ?? 0
        }

        /// What a row says at a second of the look.
        func state(of row: Row, at second: Int) -> VitalReadingState {
            if Row.powers.contains(row) {
                let figures = powerFigures(at: second)
                let sum = figures.map(row.value).reduce(0, +)
                return figures.isEmpty ? .notReadYet : .value(sum / Double(figures.count))
            }
            let reads = Row.temperatures.contains(row)
                ? temperatures + Array(stride(from: temperatures[1] + 2, through: second, by: 2))
                : [others] + (shownAt + 1 ..< second + 1)
            return reads.last { $0 <= second }.map { .value(row.value(at: $0)) } ?? .notReadYet
        }

        /// The figures the powers' means are made of at a second.
        func powerFigures(at second: Int) -> [Int] {
            stride(from: power, through: second, by: 5).suffix(6)
        }
    }

    /// The sampler asks a source used only while watched before it reads it, and that source lets go after ten seconds
    /// unwatched. So after one second or four the temperatures go on in their even seconds and the power is worked out
    /// from 40, and after a longer absence both begin again at the next second.
    nonisolated static let looks = [
        Look(testDescription: "the first", hiddenFor: nil, temperatures: [1, 2], others: 0, power: 10),
        Look(testDescription: "hidden for 1 second", hiddenFor: 1, temperatures: [42, 44], others: 42, power: 15),
        Look(testDescription: "hidden for 4 seconds", hiddenFor: 4, temperatures: [48, 50], others: 45, power: 50),
        Look(testDescription: "hidden for 30 seconds", hiddenFor: 30, temperatures: [73, 74], others: 70, power: 80),
        Look(testDescription: "hidden for a minute", hiddenFor: 60, temperatures: [103, 104], others: 100, power: 110),
    ]

    @Test(arguments: looks)
    func `a row has its newest figure of the look, or says that it is not read yet`(look: Look) async throws {
        let world = await Self.shown(Self.values())
        if let hiddenFor = look.hiddenFor {
            await Self.run(world, from: 1, through: 42)
            world.feed.setPage(nil)
            await world.board.settle()
            await Self.run(world, from: 43, through: 42 + hiddenFor)
            await world.show()
        }
        for second in look.shownAt ... look.shownAt + 40 {
            if second > look.shownAt {
                await world.wakeup(at: TimeInterval(second))
            }
            let overview = try #require(world.overview)
            for row in Row.allCases {
                let state = row.metric(in: overview)?.state(at: overview.now)
                #expect(state == look.state(of: row, at: second), "\(row) at \(second) s")
            }
            let figures = look.powerFigures(at: second).count
            if figures > 0 {
                #expect(overview.sensors?.power?.averagedOver == Double(figures) * 5, "at \(second) s")
            }
        }
    }

    // MARK: - What never comes, and what stops

    /// Sources that go on being read and give nothing, and sources that are not read at all.
    nonisolated static let silent: [(name: String, isStopped: Bool)] = [("giving nothing", false), ("not read", true)]

    @Test(arguments: silent)
    func `a figure that never comes is not read yet, then has no reading, then is gone`(
        name: String,
        isStopped: Bool
    ) async throws {
        let stopped = Dictionary(uniqueKeysWithValues: SensorReads.sources.map { ($0, TimeInterval(-60)) })
        let world = await Self.shown(Self.values(missing: -59 ... 60), stopped: isStopped ? stopped : [:])
        for second in 0 ... 60 {
            if second > 0 {
                await world.wakeup(at: TimeInterval(second))
            }
            let overview = try #require(world.overview)
            let expected: VitalReadingState = switch second {
            case ..<31: .notReadYet
            case ..<60: .noReading(nil)
            default: .unavailable(nil)
            }
            for row in Row.allCases {
                #expect(row.metric(in: overview)?.state(at: overview.now) == expected, "\(row) at \(second) s, \(name)")
            }
            let drawn = Set(overview.panels).intersection([.sensors, .gpu])
            #expect(drawn == (second < 60 ? [.sensors, .gpu] : []), "at \(second) s, \(name)")
        }
    }

    /// The last figure of each is of second 40. The means of the power stand for two intervals of its source and two
    /// seconds, through 51 (`PartPowerStopsTests`); any other figure for one interval and two seconds.
    @Test(arguments: silent)
    func `a figure that stops coming is on its way, then has no reading, then is gone`(
        name: String,
        isStopped: Bool
    ) async throws {
        let stopped = Dictionary(uniqueKeysWithValues: SensorReads.sources.map { ($0, TimeInterval(40)) })
        let world = await Self.shown(Self.values(missing: 41 ... 100), stopped: isStopped ? stopped : [:])
        await Self.run(world, from: 1, through: 43)
        for second in 44 ... 100 {
            await world.wakeup(at: TimeInterval(second))
            let overview = try #require(world.overview)
            for row in Row.allCases {
                let state = row.metric(in: overview)?.state(at: overview.now)
                let message = "\(row) at \(second) s, \(name)"
                switch second {
                case ...51 where Row.powers.contains(row):
                    guard case .value = state else {
                        Issue.record("no mean, \(message)")
                        continue
                    }
                case ..<71: #expect(state == .notReadYet, "\(message)")
                case ..<100: #expect(state == .noReading(nil), "\(message)")
                default: #expect(state == .unavailable(nil), "\(message)")
                }
            }
        }
    }
}
