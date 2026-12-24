// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import Testing

/// The records of a process and of those above it: the same way up as the resolver's, and nothing said past where it
/// ends.
@Suite("The records along a process's line")
struct ProcessTableRecordsTests {
    /// The keys of the records a table gives along a process's line.
    private static func line(_ process: ProcessKey, in table: some ProcessTable) -> [ProcessKey] {
        table.records(along: process).map(\.key)
    }

    // MARK: - The line

    @Test func `they are the process's own, then each parent's, and launchd's is not among them`() {
        var tree = Tree()
        // `launchd` is in the table here, so that it is left out by the rule and not for want of a record.
        tree.add(1, at: 0, parent: ProcessKey(pid: 0, startMicroseconds: 0), .systemDaemon)
        let shell = tree.add(500, at: 10, parent: Tree.launchd, .zsh)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let tool = tree.add(800, at: 30, parent: agent, .curl)
        // A child and a sibling: neither is above the process.
        tree.add(900, at: 40, parent: tool, .git)
        tree.add(801, at: 31, parent: agent, .ssh)

        let records = tree.snapshot.records(along: tool)

        #expect(records.map(\.key) == [tool, agent, shell])
        #expect(records == [tool, agent, shell].compactMap { tree.snapshot.process($0) })
    }

    @Test func `launchd's own line is its own record`() {
        var tree = Tree()
        tree.add(1, at: 0, parent: ProcessKey(pid: 0, startMicroseconds: 0), .systemDaemon)

        #expect(Self.line(Tree.launchd, in: tree.snapshot) == [Tree.launchd])
    }

    @Test func `a process that has exited is among them for as long as the table holds it`() {
        var tree = Tree()
        let agent = tree.add(700, at: 20, parent: Tree.launchd, .agent)
        let tool = tree.add(800, at: 30, parent: agent, .curl)
        tree.markExited(agent, at: 40)

        #expect(Self.line(tool, in: tree.snapshot) == [tool, agent])
        #expect(tree.snapshot.records(along: tool).last?.exit != nil)
    }

    // MARK: - Where it ends

    @Test func `there are none for a process the table does not hold`() {
        var tree = Tree()
        tree.add(700, at: 20, parent: Tree.launchd, .agent)

        #expect(Self.line(Tree.key(800, at: 30), in: tree.snapshot).isEmpty)
    }

    /// A pid is used again: neither the process asked about nor a parent is taken for the one that has its pid now.
    @Test func `another process on the same pid is never taken for the one that is named`() {
        var tree = Tree()
        tree.add(700, at: 20, parent: Tree.launchd, .agent)
        let child = tree.add(800, at: 30, parent: Tree.key(700, at: 5), .curl)
        let table = PidOnlyTable(snapshot: tree.snapshot)

        #expect(Self.line(child, in: table) == [child])
        #expect(Self.line(Tree.key(800, at: 31), in: table).isEmpty)
    }

    @Test func `they end at the first parent the table does not hold`() {
        var tree = Tree()
        let shell = tree.add(500, at: 10, parent: Tree.launchd, .zsh)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let tool = tree.add(800, at: 30, parent: agent, .curl)
        tree.remove(agent)

        #expect(Self.line(tool, in: tree.snapshot) == [tool])
    }

    @Test(arguments: [UnknownReason.notReported, .notCovered])
    func `they end where a parent is not known`(reason: UnknownReason) {
        var tree = Tree()
        let shell = tree.add(500, at: 10, parent: .unknown(reason), .zsh)
        let tool = tree.add(800, at: 30, parent: shell, .curl)

        #expect(Self.line(tool, in: tree.snapshot) == [tool, shell])
    }

    /// Records that name each other as parents. No process started before itself, so the way up cannot go round.
    @Test func `records that name each other as parents end it`() {
        var tree = Tree()
        let first = tree.add(500, at: 10, parent: Tree.key(501, at: 11), .zsh)
        let second = tree.add(501, at: 11, parent: first, .zsh)
        let itself = tree.add(502, at: 12, parent: Tree.key(502, at: 12), .zsh)

        #expect(Self.line(second, in: tree.snapshot) == [second, first])
        #expect(Self.line(first, in: tree.snapshot) == [first])
        #expect(Self.line(itself, in: tree.snapshot) == [itself])
    }

    @Test func `the order of the two is the table's to say, not the clock's`() {
        let fixture = WallClockSetBackTests.ClockSetBack()

        #expect(Self.line(fixture.curl, in: fixture.tree.snapshot) == [fixture.curl])
        let whole = fixture.tree.processes.reversed().map(\.key)
        #expect(Self.line(fixture.curl, in: OrderedTable(fixture.tree)) == whole)
    }

    // MARK: - The limit

    /// As many links as the resolver follows, so one record more than that, however long the line is.
    @Test(arguments: [-1, 0, 1, 40])
    func `they are never more than the resolver looks at`(beyond: Int) {
        let limit = LineageResolver<FixtureRecognizer>.depthLimit
        var tree = Tree()
        var parent = Tree.launchd
        for index in 0 ... limit + beyond {
            parent = tree.add(Int32(1000 + index), at: Int64(10 + index), parent: parent, .posixShell)
        }

        let line = Self.line(parent, in: tree.snapshot)

        #expect(line.count == min(limit + 1 + beyond, limit + 1))
        #expect(line == tree.processes.reversed().prefix(limit + 1).map(\.key))
    }

    /// The resolver's walk and this one agree on every process of a deep line: it says how it ended, and this one ends
    /// where it did.
    @Test func `they reach as far as the resolver does`() {
        let table = CutWalkTests.DeepTable(middleRuns: .otherAgent)

        for record in table.tree.processes {
            let answer = Fixture.resolve(record.key, in: table.tree)
            let last = table.tree.snapshot.records(along: record.key).last
            let reachesTheTop = last?.parent == .known(Tree.launchd)
            #expect(reachesTheTop == (answer.walkEnd == .launchd), "pid \(record.key.pid)")
        }
    }
}
