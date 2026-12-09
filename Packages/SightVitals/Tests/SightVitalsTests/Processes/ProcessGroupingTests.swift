// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

/// Processes grouped by app bundle, with figures added up only when nothing is missing from the sum.
struct ProcessGroupingTests {
    typealias Fixture = ProcessFixtures
    typealias Paths = ProcessFixtures.Paths

    private func group(_ snapshot: ProcessSnapshot, app path: String) throws -> ProcessGroup {
        try #require(snapshot.groups.first { $0.id == .app(ObservedString(path)) })
    }

    @Test func `an app's helpers are grouped with it and their figures added up`() throws {
        let previous = Fixture.pass([
            Fixture.counters(10, path: Paths.app, cpuSeconds: 1),
            Fixture.counters(11, path: Paths.helper, cpuSeconds: 1),
            Fixture.counters(12, path: Paths.renderer, cpuSeconds: 1),
            Fixture.counters(20, path: Paths.tool, cpuSeconds: 1),
        ])
        let current = Fixture.pass([
            Fixture.counters(10, path: Paths.app, cpuSeconds: 2, footprint: 100, joules: 2),
            Fixture.counters(11, path: Paths.helper, cpuSeconds: 3, footprint: 200, joules: 2),
            Fixture.counters(12, path: Paths.renderer, cpuSeconds: 5, footprint: 300, joules: 2),
            Fixture.counters(20, path: Paths.tool, cpuSeconds: 2, footprint: 50),
        ])
        let snapshot = Fixture.snapshot(previous: previous, current: current, context: Fixture.after(1))
        #expect(snapshot.groups.count == 2)
        let app = try group(snapshot, app: "/Applications/Example.app")
        #expect(app.app?.name.untrusted == "Example")
        #expect(app.processes == [Fixture.key(10), Fixture.key(11), Fixture.key(12)])
        #expect(app.cpu == .known(7))
        #expect(app.memory == .known(600))
        #expect(app.energy == .known(6))
        let tool = try #require(snapshot.groups.first { $0.id == .process(Fixture.key(20)) })
        #expect(tool.app == nil)
        #expect(tool.processes == [Fixture.key(20)])
        #expect(tool.cpu == .known(1))
    }

    @Test func `processes outside any bundle are each a group of their own, even with the same path`() {
        let current = Fixture.pass([
            Fixture.counters(20, path: Paths.tool),
            Fixture.counters(21, path: Paths.tool),
            Fixture.counters(22),
        ])
        let snapshot = Fixture.snapshot(previous: nil, current: current, context: Fixture.first)
        #expect(snapshot.groups.map(\.id) == [
            .process(Fixture.key(20)),
            .process(Fixture.key(21)),
            .process(Fixture.key(22)),
        ])
    }

    @Test func `a new member makes the group's rates unknown and leaves its memory known`() throws {
        let previous = Fixture.pass([Fixture.counters(10, path: Paths.app, cpuSeconds: 1)])
        let current = Fixture.pass([
            Fixture.counters(10, path: Paths.app, cpuSeconds: 2, footprint: 10),
            Fixture.counters(11, path: Paths.helper, cpuSeconds: 1, footprint: 20),
        ])
        let snapshot = Fixture.snapshot(previous: previous, current: current, context: Fixture.after(1))
        let app = try group(snapshot, app: "/Applications/Example.app")
        #expect(app.cpu == .unknown(.notReported))
        #expect(app.memory == .known(30))
    }

    @Test func `a member that ended makes the group's rates unknown`() throws {
        let previous = Fixture.pass([
            Fixture.counters(10, path: Paths.app, cpuSeconds: 1),
            Fixture.counters(11, path: Paths.helper, cpuSeconds: 1),
        ])
        let current = Fixture.pass([Fixture.counters(10, path: Paths.app, cpuSeconds: 2)])
        let snapshot = Fixture.snapshot(previous: previous, current: current, context: Fixture.after(1))
        let app = try group(snapshot, app: "/Applications/Example.app")
        #expect(app.processes == [Fixture.key(10)])
        #expect(app.cpu == .unknown(.notReported))
    }

    @Test func `a member that started another app's program leaves its old group's rates unknown`() throws {
        let previous = Fixture.pass([
            Fixture.counters(10, path: Paths.app, cpuSeconds: 1),
            Fixture.counters(11, path: Paths.helper, cpuSeconds: 1),
        ])
        let current = Fixture.pass([
            Fixture.counters(10, path: Paths.app, cpuSeconds: 2),
            Fixture.counters(11, path: Paths.other, cpuSeconds: 2),
        ])
        let snapshot = Fixture.snapshot(previous: previous, current: current, context: Fixture.after(1))
        #expect(try group(snapshot, app: "/Applications/Example.app").cpu == .unknown(.notReported))
        #expect(try group(snapshot, app: "/Applications/Other.app").cpu == .known(1))
    }
}

/// A member that started between two passes has its rates, so its group keeps its own.
struct ProcessGroupingNewMemberTests {
    typealias Fixture = ProcessFixtures

    @Test func `a member that started between two passes keeps the group's rates known`() throws {
        let previous = Fixture.pass([Fixture.counters(10, path: Fixture.Paths.app, cpuSeconds: 1)])
        let current = Fixture.pass([
            Fixture.counters(10, path: Fixture.Paths.app, cpuSeconds: 2),
            Fixture.counters(11, path: Fixture.Paths.helper, cpuSeconds: 1, startedAt: 0.5),
        ])
        let snapshot = Fixture.snapshot(previous: previous, current: current, context: Fixture.after(1))
        let app = try #require(snapshot.groups.first { $0.id == .app(ObservedString("/Applications/Example.app")) })
        #expect(app.cpu == .known(2))
    }
}
