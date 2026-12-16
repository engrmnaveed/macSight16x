// SPDX-License-Identifier: Apache-2.0

@testable import S6Shared
import Testing

/// Forks, program starts and ends matched through the table, and the lab trees measured from them.
struct LineageTests {
    /// The shell the lab tool is started from in these tests.
    private static let shell: Int32 = 300

    private static func process(
        _ pid: Int32,
        _ version: Int32 = 1,
        parent: Int32 = shell,
        original: Int32? = nil,
        bucket: ProcessBucket = .apple
    ) -> ProcessFacts {
        ProcessFacts(
            key: ProcessKey(pid: pid, version: version),
            parentNumber: parent,
            originalParentNumber: original ?? parent,
            bucket: bucket
        )
    }

    /// The lab tool started from the shell: a fork of the shell, then the lab's program in the child.
    private static func startLab(_ lineage: inout Lineage, pid: Int32) {
        lineage.fork(parent: ProcessKey(pid: shell, version: 1), child: process(pid))
        lineage.programStart(before: ProcessKey(pid: pid, version: 1), after: process(pid, 2, bucket: .ourLab))
    }

    @Test func `a fork and its child's end match, through a program start under a new version`() {
        var lineage = Lineage(capacity: 64)
        lineage.fork(parent: ProcessKey(pid: 1, version: 1), child: Self.process(10))
        lineage.programStart(before: ProcessKey(pid: 10, version: 1), after: Self.process(10, 2))
        lineage.end(Self.process(10, 2))
        let record = lineage.record
        #expect(record.forks == 1 && record.programStarts == 1 && record.ends == 1)
        #expect(record.programStartsMatched == 1)
        #expect(record.endsMatchingFork == 1)
        #expect(record.endsUnmatched == 0)
        #expect(record.tableHeld == 0)
    }

    @Test func `a process from before the client is untracked, and its end unmatched or matching its start`() {
        var lineage = Lineage(capacity: 64)
        lineage.end(Self.process(20))
        lineage.programStart(before: ProcessKey(pid: 21, version: 1), after: Self.process(21, 2))
        lineage.end(Self.process(21, 2))
        lineage.end(Self.process(21, 1))
        let record = lineage.record
        #expect(record.endsUnmatched == 2)
        #expect(record.programStartsUntracked == 1)
        #expect(record.endsMatchingStart == 1)
    }

    @Test func `the burst shows one lab process with forty children, each matched at its end`() {
        var lineage = Lineage(capacity: 256)
        Self.startLab(&lineage, pid: 100)
        for child in Int32(101) ... 140 {
            lineage.fork(parent: ProcessKey(pid: 100, version: 2), child: Self.process(child, parent: 100))
            lineage.end(Self.process(child, parent: 100))
        }
        let lab = lineage.lab
        #expect(lab.labStarts == 1)
        #expect(lab.labForks == 40)
        #expect(lab.labEnds == 40 && lab.labEndsMatchingFork == 40)
        #expect(lab.trees.first { $0.tree == .burst } == LabTreeRecord(tree: .burst, expected: 40, seen: 40))
        #expect(lab.deepestGeneration == 1)
    }

    @Test func `the chain shows forty forks below its root`() {
        var lineage = Lineage(capacity: 256)
        Self.startLab(&lineage, pid: 200)
        var parent = ProcessKey(pid: 200, version: 2)
        for child in Int32(201) ... 240 {
            lineage.fork(parent: parent, child: Self.process(child, parent: parent.pid))
            parent = ProcessKey(pid: child, version: 1)
        }
        #expect(lineage.lab.deepestGeneration == 40)
        #expect(lineage.lab.largestFamily == 1)
        #expect(lineage.lab.trees.first { $0.tree == .chain }?.seen == 40)
    }

    @Test func `the double fork shows a grandchild that ends with another parent`() {
        var lineage = Lineage(capacity: 64)
        Self.startLab(&lineage, pid: 300 + 1)
        lineage.fork(parent: ProcessKey(pid: 301, version: 2), child: Self.process(302, parent: 301))
        lineage.fork(parent: ProcessKey(pid: 302, version: 1), child: Self.process(303, parent: 302))
        lineage.end(Self.process(302, parent: 301))
        lineage.end(Self.process(303, parent: FirstProcess.number, original: 302))
        #expect(lineage.lab.endedReparented == 1)
        #expect(lineage.lab.trees.first { $0.tree == .doubleFork }?.seen == 1)
    }

    @Test func `the open helper is a lab program the first process made, and a lab under the shell is not one`() {
        var lineage = Lineage(capacity: 64)
        Self.startLab(&lineage, pid: 400)
        lineage.programStart(
            before: ProcessKey(pid: 401, version: 1),
            after: Self.process(401, 2, parent: FirstProcess.number, bucket: .ourLab)
        )
        #expect(lineage.lab.labStarts == 2)
        #expect(lineage.lab.startedByFirstProcess == 1)
    }

    @Test func `a lab child that starts another program leaves the lab tree`() {
        var lineage = Lineage(capacity: 64)
        Self.startLab(&lineage, pid: 500)
        lineage.fork(parent: ProcessKey(pid: 500, version: 2), child: Self.process(501, parent: 500))
        lineage.programStart(before: ProcessKey(pid: 501, version: 1), after: Self.process(501, 2, parent: 500))
        lineage.fork(parent: ProcessKey(pid: 501, version: 2), child: Self.process(502, parent: 501))
        lineage.end(Self.process(502, parent: 501))
        #expect(lineage.lab.labForks == 1)
        #expect(lineage.lab.labEnds == 0)
    }

    @Test func `processes past the table's room are counted, not kept`() {
        var lineage = Lineage(capacity: 16)
        for child in Int32(1) ... 20 {
            lineage.fork(parent: ProcessKey(pid: 0, version: 0), child: Self.process(child))
        }
        let record = lineage.record
        #expect(record.tableCapacity == 16)
        #expect(record.tableHeld == 16)
        #expect(record.tableFull == 4)
    }

    /// Processes whose ends are lost stay until the table is full; then each new one is counted and not kept, the
    /// table holds no more, and an end that does arrive frees its room for the next.
    @Test func `ends that never arrive fill the table to its room and no further, and are counted`() {
        var lineage = Lineage(capacity: 16)
        for child in Int32(1) ... 16 {
            lineage.fork(parent: ProcessKey(pid: 0, version: 0), child: Self.process(child))
        }
        for child in Int32(17) ... 40 {
            lineage.fork(parent: ProcessKey(pid: 0, version: 0), child: Self.process(child))
            lineage.end(Self.process(child))
        }
        var record = lineage.record
        #expect(record.tableHeld == 16)
        #expect(record.tableFull == 24)
        #expect(record.endsUnmatched == 24)
        lineage.end(Self.process(1))
        lineage.fork(parent: ProcessKey(pid: 0, version: 0), child: Self.process(41))
        record = lineage.record
        #expect(record.tableHeld == 16)
        #expect(record.tableFull == 24)
        #expect(record.endsMatchingFork == 1)
    }

    @Test func `field presence is counted per kind of event`() {
        var lineage = Lineage(capacity: 64)
        var child = Self.process(600, parent: 1, original: 2)
        child.parent = ProcessKey(pid: 1, version: 1)
        child.responsible = ProcessKey(pid: 3, version: 1)
        child.hasStartTime = true
        child.hasSigningID = true
        lineage.fork(parent: ProcessKey(pid: 1, version: 1), child: child)
        let presence = lineage.record.presence
        #expect(presence.map(\.kind) == [.processStart, .fork, .processEnd])
        let forks = presence[1]
        #expect(forks.seen == 1 && forks.withStartTime == 1 && forks.withSigningIdentity == 1)
        #expect(forks.withParentAndResponsible == 1 && forks.responsibleNotParent == 1 && forks.reparented == 1)
        #expect(forks.withTerminal == 0 && forks.teamSigned == 0)
        #expect(presence[0].seen == 0 && presence[2].seen == 0)
    }
}
