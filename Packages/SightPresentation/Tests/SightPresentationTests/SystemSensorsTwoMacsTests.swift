// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
@testable import SightUI
import SightVitals
import Testing

/// What the Sensors panel says at 4×, row by row, on the two Macs it was looked at on, whose sources answer otherwise
/// (docs/engineering/vitals/component-power.md §1.1, docs/engineering/vitals/fans.md §4.1): one with two fans and
/// counters that count, and a laptop with an M1 and no fan, whose controller has no `FNum` key and whose one energy
/// counter stands still. `ComponentPowerStandingStillTests` and `FanSourceTests` have what makes the sources say so.
@Suite(.hangCeiling)
@MainActor
struct SystemSensorsTwoMacsTests {
    static let power = ComponentPowerMetric.source
    static let temperatures = ["SSD", "Battery", "Other sensors"]
    static let fans = ["Fan 1", "Fan 2"]
    static let powers = ["Processor", "Memory", "Neural Engine"]
    static let noFanSpeed = "This Mac doesn't report fan speed. Temperatures still work."

    /// The sources' answers on the M1 laptop.
    static let fanlessM1: [MetricSourceID: SourceCapabilities] = {
        var table = SystemTable.laptop
        table[FanMetric.source] = .unavailable(.interfaceMissing)
        table[power] = .unavailable(.interfaceMissing)
        return table
    }()

    /// A Mac with these answers, shown at 4×, where a source that cannot read records nothing.
    static func shown(_ table: [MetricSourceID: SourceCapabilities]) async -> SystemWorld {
        var world = await SystemWorld.make(table: table, sources: Set(SystemTable.laptop.keys))
        world.stopped = Dictionary(uniqueKeysWithValues: SensorReads.sources
            .filter { table[$0]?.isAvailable != true }.map { ($0, -60) })
        await world.record(from: -10)
        world.feed.setDepth(.detail)
        await world.show()
        return world
    }

    static func panel(in world: SystemWorld) throws -> SystemPanelModel {
        let overview = try #require(world.overview)
        return try #require(SystemPanelModel.make(.sensors, in: overview, formatter: FixedRendering.formatter))
    }

    static func rows(in world: SystemWorld) throws -> [SystemPanelModel.Reading] {
        guard case let .rows(rows) = try panel(in: world).readings else { return [] }
        return rows
    }

    @Test func `the M1 laptop never has a row for a power or a fan, and says so of the fans alone`() async throws {
        let world = await Self.shown(Self.fanlessM1)
        for second in 1 ... 70 {
            await world.wakeup(at: TimeInterval(second))
            #expect(try Self.rows(in: world).map(\.name) == Self.temperatures, "at \(second) s")
            #expect(try Self.panel(in: world).missingNote == Self.noFanSpeed, "at \(second) s")
        }
    }

    @Test func `the Mac with fans has a row for each fan and each power, and no such sentence`() async throws {
        let world = await Self.shown(SystemTable.laptop)
        for second in 1 ... 70 {
            await world.wakeup(at: TimeInterval(second))
            let names = try Self.rows(in: world).map(\.name)
            #expect(names == Self.temperatures + Self.fans + Self.powers, "at \(second) s")
            #expect(try Self.panel(in: world).missingNote == nil, "at \(second) s")
        }
        #expect(try Self.rows(in: world).suffix(3).map(\.spoken.value) == [
            "6.1 watts over 30 seconds", "1.2 watts over 30 seconds", "0 watts over 30 seconds",
        ])
    }

    /// A key that is there and says 0 is the Mac's own word that it has no fan. Then nothing is missing.
    @Test func `a Mac that says it has no fan is not told that its speed is missing`() async throws {
        var table = Self.fanlessM1
        table[FanMetric.source] = .unavailable(.hardwareAbsent)
        let world = await Self.shown(table)
        #expect(try Self.rows(in: world).map(\.name) == Self.temperatures)
        #expect(try Self.panel(in: world).missingNote == nil)
    }

    /// The source answers a moment after the first look, once it has seen its counters move or stand still.
    @Test func `no power has a row before its source has answered, and then each part it has`() async throws {
        let answers: [(SourceCapabilities, [String])] = [
            (SystemTable.partPower, Self.powers),
            (SourceCapabilities(coverage: [ComponentPowerMetric.memory: .exact], rule: SystemTable.partPower.rule), [
                "Memory",
            ]),
            (.unavailable(.interfaceMissing), []),
        ]
        for (answer, powers) in answers {
            let world = await Self.shown(SystemTable.laptop.filter { $0.key != Self.power })
            #expect(world.overview?.sensors?.power == nil)
            #expect(try Self.rows(in: world).map(\.name) == Self.temperatures + Self.fans)
            await world.feed.take(world.provider.set(answer, of: Self.power))
            await world.feed.settle()
            let rows = try Self.rows(in: world)
            #expect(rows.map(\.name) == Self.temperatures + Self.fans + powers)
            #expect(rows.suffix(powers.count).allSatisfy { $0.spoken.value == "not read yet" })
        }
    }
}
