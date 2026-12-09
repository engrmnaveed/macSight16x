// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import Testing

/// A table that orders processes by when it saw them start, not by the wall clock: what a provider with a
/// start stamp that does not follow the wall clock could supply.
struct OrderedTable: ProcessTable {
    var snapshot: ProcessSnapshot
    var order: [ProcessKey: Int]

    init(_ tree: Tree) {
        snapshot = tree.snapshot
        order = Dictionary(uniqueKeysWithValues: tree.processes.enumerated().map { ($1.key, $0) })
    }

    func process(_ key: ProcessKey) -> ObservedProcess? {
        snapshot.process(key)
    }

    func started(_ earlier: ProcessKey, before later: ProcessKey) -> Bool {
        guard let first = order[earlier], let second = order[later] else { return false }
        return first < second
    }
}

/// A table with a bug: it finds a record by pid alone, whatever start time is asked.
struct PidOnlyTable: ProcessTable {
    var snapshot: ProcessSnapshot

    func process(_ key: ProcessKey) -> ObservedProcess? {
        snapshot.processes.first { $0.key.pid == key.pid }
    }
}

@Suite("A table that answers for another process")
struct WrongRecordTests {
    @Test func `a record for another start time on the same pid counts as not found`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        tree.add(800, at: 30, parent: shell, .curl)
        let table = PidOnlyTable(snapshot: tree.snapshot)
        var memory = AttributionMemory()

        let result = Fixture.resolver.resolve(Tree.key(800, at: 31), in: table, memory: &memory)

        #expect(result.actor == .notKnown(.notReported))
        #expect(result.walkEnd == .notInTable)
        #expect(!table.isRunning(Tree.key(800, at: 31)))
    }

    @Test func `a parent the table answers with a newer process on its pid is gone, not that process`() {
        // The parent (pid 700, started at 5 s) exited; pid 700 now runs an agent.
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        tree.add(700, at: 20, parent: shell, .agent)
        let child = tree.add(800, at: 30, parent: Tree.key(700, at: 5), .curl)
        var memory = AttributionMemory()

        let result = Fixture.resolver.resolve(child, in: PidOnlyTable(snapshot: tree.snapshot), memory: &memory)

        #expect(result.session == nil)
        #expect(result.walkEnd == .parentGone)
    }
}

@Suite("A wall clock set back")
struct WallClockSetBackTests {
    /// An agent runs a shell; then the clock is set back a minute and the shell runs curl. Curl's start time
    /// reads earlier than the shell's, though it started later.
    struct ClockSetBack {
        var tree = Tree()
        var agent: ProcessKey
        var curl: ProcessKey

        init() {
            let shell = Fixture.terminalShell(in: &tree)
            agent = tree.add(700, at: 20, parent: shell, .agent)
            let subshell = tree.add(701, at: 80, parent: agent, .posixShell)
            curl = tree.add(702, at: 25, parent: subshell, .curl)
        }
    }

    @Test func `a chain whose clock was set back midway stops there, incomplete, with no session`() {
        let fixture = ClockSetBack()

        let result = Fixture.resolve(fixture.curl, in: fixture.tree)

        #expect(result.walkEnd == .parentNotOlder)
        #expect(result.strength == .incomplete)
        #expect(result.session == nil)
        #expect(result.actor == Fixture.program(.curl))
    }

    @Test func `a table that orders processes without the wall clock lets the walk through`() {
        let fixture = ClockSetBack()
        var memory = AttributionMemory()

        let result = Fixture.resolver.resolve(fixture.curl, in: OrderedTable(fixture.tree), memory: &memory)

        #expect(result.actor == Fixture.session(fixture.agent))
        #expect(result.link == .ancestor(depth: 2))
        #expect(result.strength == .observed)
    }

    @Test func `a responsible process is held to the same order`() {
        var tree = Tree()
        // The helper starts after the clock is set back, so the agent app reads as the younger of the two.
        let assistant = tree.add(470, at: 30, parent: Tree.launchd, .assistant)
        let fetcher = tree.add(471, at: 9, parent: Tree.launchd, .assistantFetcher, responsible: assistant)
        var memory = AttributionMemory()

        let byWallClock = Fixture.resolve(fetcher, in: tree)
        let byOrder = Fixture.resolver.resolve(fetcher, in: OrderedTable(tree), memory: &memory)

        #expect(byWallClock.session == nil)
        #expect(byWallClock.link == .itself)
        #expect(byOrder.actor == Fixture.session(assistant, FixtureRecognizer.assistant))
        #expect(byOrder.link == .responsibleProcess(assistant))
    }

    @Test func `by default a table compares start times, and equal times are not an order`() {
        let snapshot = Tree().snapshot
        let early = Tree.key(10, at: 5)
        let late = Tree.key(11, at: 6)

        #expect(snapshot.started(early, before: late))
        #expect(!snapshot.started(late, before: early))
        #expect(!snapshot.started(early, before: Tree.key(12, at: 5)))
    }
}
