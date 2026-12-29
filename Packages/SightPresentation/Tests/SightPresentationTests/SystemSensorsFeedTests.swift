// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// The overview's Sensors and GPU panels from the feed (docs/engineering/views.md §11; `docs/decisions.md` #42): what
/// is claimed at which depth, what each source's answer makes of its panel, and what hides and comes back.
@Suite(.hangCeiling)
@MainActor
struct SystemSensorsFeedTests {
    typealias World = SystemWorld
    static let start = SystemWorld.start

    /// A world with a minute of readings, shown at a depth.
    static func shown(
        table: [MetricSourceID: SourceCapabilities] = SystemTable.laptop,
        sources: Set<MetricSourceID>? = nil,
        values: SystemValues? = nil,
        at depth: Depth = .glance
    ) async -> World {
        let world = await World.make(table: table, sources: sources, values: values)
        await world.record(from: -60)
        world.feed.setDepth(depth)
        await world.show()
        return world
    }

    /// What a figure says now.
    static func state(_ metric: VitalMetric?, in world: World) -> VitalReadingState? {
        world.overview.flatMap { metric?.state(at: $0.now) }
    }

    // MARK: - Figures

    @Test func `the panels have the sources' figures`() async throws {
        let world = await Self.shown()
        let sensors = try #require(world.overview?.sensors)
        #expect(Self.state(sensors.hottest.now, in: world) == .value(58))
        #expect(sensors.hottest.now.unit == .celsius)
        #expect(sensors.hottest.history.points.count > 25)
        #expect(Self.state(sensors.ssd, in: world) == .value(41))
        #expect(Self.state(sensors.battery, in: world) == .value(33))
        #expect(Self.state(sensors.otherSensors, in: world) == .value(58))
        guard case let .speeds(speeds) = sensors.fans else {
            Issue.record("the fans' speeds are known")
            return
        }
        #expect(speeds.map { Self.state($0, in: world) } == [.value(2350), .value(2330)])
        #expect(sensors.power == nil, "the parts' power is not shown at 1×")
        let gpu = try #require(world.overview?.gpu)
        #expect(Self.state(gpu.usage.now, in: world) == .value(0.12))
        #expect(gpu.usage.history.points.count > 55)
    }

    // MARK: - The parts' power, from 4×

    /// `docs/decisions.md` #42 D: read only while something that shows it is open. The depth goes to 4× and back while
    /// no page is seen, so a claim made then would be in the list.
    @Test func `the parts' power is claimed only while the overview shows it`() async {
        let world = await Self.shown()
        let calm = SystemPresence.overviewSources
        let whole = calm.union([ComponentPowerMetric.source])
        let steps: [@MainActor (SystemFeed) -> Void] = [
            { $0.setDepth(.detail) }, { $0.setDepth(.inspect) }, { $0.setDepth(.glance) }, { $0.setDepth(.detail) },
            { $0.setPage(.cpu) }, { $0.setDepth(.inspect) }, { $0.setPage(nil) }, { $0.setDepth(.glance) },
            { $0.setDepth(.detail) }, { $0.setDepth(.glance) }, { $0.setPage(.overview) },
        ]
        for step in steps {
            step(world.feed)
            await world.board.settle()
        }
        await world.feed.settle()
        #expect(await world.provider.attentions.map(\.watched) == [
            calm, whole, calm, whole, [CPUFacts.source], [], calm,
        ])
    }

    /// When each figure comes is `SystemSensorsLookTests`'.
    @Test func `going to 4 times shows the parts' power at once, and coming back lets go of it`() async throws {
        let world = await Self.shown()
        world.feed.setDepth(.detail)
        await world.feed.settle()
        await world.board.settle()
        let waiting = try #require(world.overview?.sensors?.power)
        #expect(Self.state(waiting.processor, in: world) == .notReadYet)
        for second in 1 ... 40 {
            await world.wakeup(at: TimeInterval(second))
        }
        let power = try #require(world.overview?.sensors?.power)
        for (metric, watts) in [(power.processor, 6.1), (power.memory, 1.2), (power.neuralEngine, 0)] {
            guard case let .value(mean) = Self.state(metric, in: world) else {
                Issue.record("no mean of \(watts) W")
                continue
            }
            #expect(abs(mean - watts) < 1e-9)
        }
        let built = world.feed.overviewsBuilt
        world.feed.setDepth(.inspect)
        await world.feed.settle()
        #expect(world.feed.overviewsBuilt == built, "16× shows what 4× does")
        world.feed.setDepth(.glance)
        await world.feed.settle()
        #expect(world.overview?.sensors?.power == nil)
    }

    // MARK: - What a source says

    /// Not answered is drawn loading, never left out and never given a reason. But for the parts' power: a Mac can give
    /// none, so it has no row until its source has said which parts it has (`SystemSensorsTwoMacsTests`).
    @Test func `sources that have not answered are loading`() async throws {
        let undocumented = [TemperatureMetric.source, FanMetric.source, GPUMetric.source, ComponentPowerMetric.source]
        let table = SystemTable.laptop.filter { !undocumented.contains($0.key) }
        let world = await Self.shown(table: table, sources: Set(SystemTable.laptop.keys), at: .detail)
        let sensors = try #require(world.overview?.sensors)
        for metric in [sensors.hottest.now, sensors.ssd, sensors.battery, sensors.otherSensors] {
            #expect(metric.availability == .notAnsweredYet)
        }
        #expect(sensors.fans == .notReadYet)
        #expect(sensors.power == nil)
        #expect(world.overview?.gpu?.usage.now.availability == .notAnsweredYet)
        #expect(world.overview?.panels.suffix(2) == [.sensors, .gpu])
    }

    /// No fans is what the source says of the Mac; fans whose speed it cannot read are another matter.
    @Test func `what is said of the fans is what their source says`() async {
        var table = SystemTable.laptop
        table[FanMetric.source] = .unavailable(.hardwareAbsent)
        #expect(await Self.shown(table: table).overview?.sensors?.fans == .noFans)
        table[FanMetric.source] = .unavailable(.interfaceMissing)
        #expect(await Self.shown(table: table).overview?.sensors?.fans == .notReported)
        table[FanMetric.source] = SourceCapabilities(coverage: [FanMetric.speed: .unavailable])
        #expect(await Self.shown(table: table).overview?.sensors?.fans == .notReported)
        table[FanMetric.source] = nil
        #expect(await Self.shown(table: table).overview?.sensors?.fans == .notReadYet)
    }

    /// Which fans there are comes from the facts, which are read apart from the speeds.
    @Test func `without its facts the fans are not read yet, or not reported`() async {
        let facts: [(UnknownReason, SystemFans)] = [(.notReported, .notReadYet), (.notCovered, .notReported)]
        for (reason, fans) in facts {
            let world = await Self.shown()
            await world.provider.setFacts(of: FanMetric.source, unknown: reason)
            await world.wakeup(at: 1)
            #expect(world.overview?.sensors?.fans == fans, "\(reason)")
        }
    }

    @Test func `the panels go with their sources`() async {
        let cases: [(missing: [MetricSourceID], left: [SystemPanelKind])] = [
            ([TemperatureMetric.source], [.sensors, .gpu]),
            ([FanMetric.source], [.sensors, .gpu]),
            ([TemperatureMetric.source, FanMetric.source], [.gpu]),
            ([GPUMetric.source], [.sensors]),
        ]
        for (missing, left) in cases {
            let world = await Self.shown(table: SystemTable.laptop.filter { !missing.contains($0.key) }, at: .detail)
            #expect(world.overview?.panels == [.cpu, .memory, .network, .disk, .battery] + left, "\(missing)")
            #expect((world.overview?.sensors != nil) == left.contains(.sensors), "\(missing)")
        }
    }

    /// A part this Mac has no sensor for is not waited for.
    @Test func `a temperature that is not covered is unavailable at once`() async throws {
        var table = SystemTable.laptop
        table[TemperatureMetric.source] = SourceCapabilities(
            coverage: [TemperatureMetric.hottest: .exact, TemperatureMetric.ssd: .exact],
            rule: SystemTable.temperature.rule
        )
        let sensors = try #require(await Self.shown(table: table).overview?.sensors)
        #expect(sensors.hottest.now.availability == .available)
        #expect(sensors.ssd.availability == .available)
        #expect(sensors.battery.availability == .unavailable(nil))
        #expect(sensors.otherSensors.availability == .unavailable(nil))
    }

    // MARK: - What stops

    /// `docs/decisions.md` #42: what shows a figure hides when its source breaks, silently or with figures that cannot
    /// be right, and comes back with the next one that can.
    @Test(arguments: [nil, 7.5])
    func `a GPU that gives no figure for a minute has no panel until it does`(broken: Double?) async {
        var values = SystemValues()
        values.gpu = { time in
            let second = time.timeIntervalSince(History.base)
            return second > 0 && second < 80 ? broken : 0.12
        }
        let world = await Self.shown(values: values)
        for second in 1 ... 59 {
            await world.wakeup(at: TimeInterval(second))
        }
        #expect(world.overview?.panels.contains(.gpu) == true)
        for second in 60 ... 79 {
            await world.wakeup(at: TimeInterval(second))
        }
        #expect(world.overview?.panels.contains(.gpu) == false)
        #expect(world.overview?.panels.contains(.sensors) == true)
        await world.wakeup(at: 80)
        #expect(world.overview?.panels.contains(.gpu) == true)
    }

    /// One fan silent for a minute loses its row and not its number; the other keeps both.
    @Test func `a fan silent for a minute is unavailable, in its place`() async {
        var values = SystemValues()
        values.fanSpeeds = { $0 > History.base ? [nil, 2330] : [2350, 2330] }
        let world = await Self.shown(values: values)
        for second in 1 ... 61 {
            await world.wakeup(at: TimeInterval(second))
        }
        guard case let .speeds(speeds) = world.overview?.sensors?.fans else {
            Issue.record("one fan's speed is known")
            return
        }
        #expect(speeds.map(\.availability) == [.unavailable(nil), .available])
    }

    /// The minute is a minute on screen: a figure from before the page was hidden is not waited for from then.
    @Test func `coming back into sight waits the minute again`() async {
        var values = SystemValues()
        values.hottest = { $0 > History.base ? nil : 58 }
        let world = await Self.shown(values: values)
        world.feed.setPage(nil)
        await world.board.settle()
        world.clock.set(Self.start.addingTimeInterval(600))
        await world.show()
        await world.wakeup(at: 602)
        #expect(world.overview?.sensors?.hottest.now.availability == .available)
        for second in 603 ... 661 {
            await world.wakeup(at: TimeInterval(second))
        }
        #expect(world.overview?.sensors?.hottest.now.availability == .unavailable(nil))
        #expect(world.overview?.sensors?.ssd.availability == .available)
    }

    /// The page's wakeups wait for the sources macOS documents, and for no other: these four never hold up a figure.
    @Test func `sources macOS does not document never hold up the page`() async {
        var world = await Self.shown()
        world.stopped = [TemperatureMetric.source: 0, FanMetric.source: 0, GPUMetric.source: 0]
        let built = world.feed.overviewsBuilt
        for second in 1 ... 5 {
            await world.wakeup(at: TimeInterval(second))
        }
        #expect(world.feed.overviewsBuilt == built + 5)
        #expect(SystemRoute.overview.wakeupSources.isDisjoint(with: [
            TemperatureMetric.source, FanMetric.source, GPUMetric.source, ComponentPowerMetric.source,
        ]))
    }
}
