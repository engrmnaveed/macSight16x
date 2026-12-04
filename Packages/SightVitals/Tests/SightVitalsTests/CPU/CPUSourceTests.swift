// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals
import Testing

struct CPUSourceTests {
    typealias Fixture = CPUFixtures

    static let before = Fixture.snapshot([Fixture.ticks(100, 50, 850), Fixture.ticks(500, 400, 3000)])
    static let after = Fixture.snapshot([Fixture.ticks(160, 70, 870), Fixture.ticks(510, 410, 3080)])

    static func source(levelCount: Int?, _ snapshots: [CPUSnapshot?]) -> CPUSource {
        let script = SnapshotScript(snapshots)
        return CPUSource(levelCount: levelCount, read: { script.next() })
    }

    // MARK: With made-up counters

    @Test func `the source is called cpu`() {
        #expect(CPUSource().id == "cpu")
    }

    @Test func `the first read gives no usage, the next read gives the change`() async throws {
        let source = Self.source(levelCount: nil, [Self.before, Self.after])
        let first = try await source.sample(context: Fixture.first)
        let second = try await source.sample(context: Fixture.continuous)

        #expect(Fixture.group(first, .machine) == Fixture.unknownGroup)
        #expect(Fixture.close(Fixture.shares(second, .machine), [0.5, 0.35, 0.15, 0.5]))
        let capabilities = CPUSource.capabilities(givesLevels: false)
        #expect(capabilities.contradictions(in: first).isEmpty)
        #expect(capabilities.contradictions(in: second).isEmpty)
    }

    @Test func `a read after a failed read gives no usage, the one after it does`() async throws {
        let later = Fixture.snapshot([Fixture.ticks(200, 80, 920), Fixture.ticks(520, 420, 3160)])
        let source = Self.source(levelCount: nil, [Self.before, nil, Self.after, later])

        _ = try await source.sample(context: Fixture.first)
        await #expect(throws: SampleFailure.readFailed) {
            try await source.sample(context: Fixture.continuous)
        }
        // The sampler counts the failed slot as a break, so the read after it is not continuous.
        let afterFailure = try await source.sample(context: Fixture.afterHole)
        let next = try await source.sample(context: Fixture.continuous)

        #expect(Fixture.group(afterFailure, .machine) == Fixture.unknownGroup)
        // From `after` to `later`: core 0 moved 40, 10, 50; core 1 moved 10, 10, 80.
        #expect(Fixture.close(Fixture.shares(next, .machine), [0.35, 0.25, 0.1, 0.65]))
    }

    @Test func `a source with no counters to read is unavailable`() async {
        let source = Self.source(levelCount: 1, [nil, Fixture.snapshot([])])
        #expect(await source.capabilities() == .unavailable(.interfaceMissing))
        #expect(await source.capabilities() == .unavailable(.interfaceMissing))
    }

    @Test func `with one level, the source gives that level`() async throws {
        let source = Self.source(levelCount: 1, [Self.before, Self.before, Self.after])
        let capabilities = await source.capabilities()
        _ = try await source.sample(context: Fixture.first)
        let readings = try await source.sample(context: Fixture.continuous)

        #expect(capabilities == CPUSource.capabilities(givesLevels: true))
        #expect(Fixture.close(Fixture.shares(readings, .level, .index(0)), [0.5, 0.35, 0.15, 0.5]))
        #expect(Fixture.group(readings, .level, .index(1)) == [nil, nil, nil, nil])
        #expect(capabilities.contradictions(in: readings).isEmpty)
    }

    @Test(arguments: [nil, 2, 3])
    func `with more levels, or none reported, the source leaves levels out`(levelCount: Int?) async throws {
        let source = Self.source(levelCount: levelCount, [Self.before, Self.before, Self.after])
        let capabilities = await source.capabilities()
        _ = try await source.sample(context: Fixture.first)
        let readings = try await source.sample(context: Fixture.continuous)

        #expect(capabilities == CPUSource.capabilities(givesLevels: false))
        #expect(capabilities.coverage(of: CPUMetric.levelUsage) == .unavailable)
        #expect(!readings.keys.contains { CPUUsage.Names.level.all.contains($0.name) })
        #expect(capabilities.contradictions(in: readings).isEmpty)
    }

    @Test func `every metric the source names is exact, and the level names only with levels`() {
        let without = CPUSource.capabilities(givesLevels: false)
        let with = CPUSource.capabilities(givesLevels: true)

        #expect(without.coverage.count == 11)
        #expect(with.coverage.count == 15)
        #expect(with.coverage.values.allSatisfy { $0 == .exact })
        #expect(without.rule == .standard)
    }

    // MARK: On this Mac

    @Test func `two reads in a row on this Mac are honest and add up`() async throws {
        let source = CPUSource()
        let capabilities = await source.capabilities()
        #expect(capabilities.isAvailable)

        let first = try await source.sample(context: Fixture.first)
        let second = try await source.sample(context: Fixture.continuous)
        #expect(capabilities.contradictions(in: first).isEmpty)
        #expect(capabilities.contradictions(in: second).isEmpty)

        let cores = second.keys.filter { $0.name == CPUMetric.coreUsage }.count
        #expect(cores >= 1)
        #expect(Fixture.group(first, .machine) == Fixture.unknownGroup)
        for (metric, reading) in second {
            guard case let .known(value) = reading else { continue }
            #expect(value >= 0, "\(metric.name.text)")
            if !CPUUsage.loadNames.contains(metric.name) {
                #expect(value <= 1, "\(metric.name.text)")
            }
        }
        // Wherever a group has figures, user, system and idle add up to 1 and usage is user plus system.
        let groups = [(CPUUsage.Names.machine, MetricInstance?.none)] + (0 ..< cores).map { (.core, .index($0)) }
        for (names, instance) in groups {
            guard let shares = Fixture.shares(second, names, instance) else { continue }
            #expect(abs(shares[1] + shares[2] + shares[3] - 1) < 1e-9)
            #expect(abs(shares[0] - shares[1] - shares[2]) < 1e-9)
        }
    }

    @Test func `the load averages on this Mac are known and not negative`() async throws {
        let readings = try await CPUSource().sample(context: Fixture.first)
        for name in CPUUsage.loadNames {
            guard case let .known(value) = readings[MetricID(name)] else {
                Issue.record("\(name.text) is not known")
                continue
            }
            #expect(value >= 0)
        }
    }
}
