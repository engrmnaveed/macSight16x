// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightSampling
import Testing

/// How a list reads its processes: each key once, a parent's key inside the span its child's two records bracket, and
/// the confirming read that gives no start time for another account's process.
struct ProcessListReadTests {
    static let shell = Fixture.key(30, started: 2)
    static let tool = Fixture.key(40, started: 3)
    /// A process whose parent has a higher pid than it, as after the pids came round.
    static let helper = Fixture.key(20, started: 5)
    static let daemon = Fixture.key(50, started: 1)

    static func script() -> ScriptedProcessCalls.Script {
        var script = Kernel.script(tool, parent: shell)
        script.pids = .success(PIDList(pids: [1, 20, 30, 40, 50], isComplete: true))
        script.records[1] = [Kernel.record(Fixture.launchd, parent: 0, owner: Fixture.other, name: "launchd")]
        script.records[30] = [Kernel.record(shell)]
        script.records[20] = [Kernel.record(helper, parent: 50)]
        script.records[50] = [Kernel.record(daemon, owner: Fixture.other, name: "example-daemon")]
        for pid: Int32 in [1, 20, 30, 50] {
            script.paths[pid] = Kernel.bytes("/opt/example/bin/example-tool")
        }
        return script
    }

    static func list(_ script: ScriptedProcessCalls.Script) -> ([Int32: ProcessFacts], ScriptedProcessCalls) {
        let calls = ScriptedProcessCalls(script)
        let read = ProcessRead(calls: calls, personUserID: Fixture.person)
        guard case let .success(list) = read.list() else { return ([:], calls) }
        var facts: [Int32: ProcessFacts] = [:]
        for reading in list.processes {
            facts[reading.pid] = try? reading.facts.get()
        }
        return (facts, calls)
    }

    @Test func `each key is read once; a parent read after its child gives its key from that read`() {
        let (facts, calls) = Self.list(Self.script())
        #expect(facts[40]?.parent == .known(Self.shell))
        #expect(facts[30]?.parent == .known(Fixture.launchd))
        #expect(facts[20]?.parent == .known(Self.daemon))
        // Highest pid first: the daemon's key was read before the helper's first record, so it is read again; pid 0,
        // launchd's parent, is not listed and is read once, and has no process here.
        #expect(calls.keyReads == [50: 2, 40: 1, 30: 1, 20: 1, 1: 1, 0: 1])
    }

    @Test func `a parent re-parented between the child's two records in a list is not reported`() {
        var script = Self.script()
        script.records[40] = [Kernel.record(Self.tool, parent: 30), Kernel.record(Self.tool, parent: 1)]
        #expect(Self.list(script).0[40]?.parent == .unknown(.notReported))
    }

    @Test func `a process that exits between its two records in a list is gone`() {
        var script = Self.script()
        script.records[40] = [Kernel.record(Self.tool), Kernel.record(Self.tool, exited: true)]
        let calls = ScriptedProcessCalls(script)
        let list = try? ProcessRead(calls: calls, personUserID: Fixture.person).list().get()
        #expect(list?.processes.first { $0.pid == 40 }?.facts == .failure(.gone))
    }

    @Test func `another account's process is confirmed without a start time, by owner, name and parent`() throws {
        var script = Kernel.script(Self.tool)
        script.records[Self.tool.pid] = [Kernel.record(Self.tool, owner: Fixture.other)]
        script.rechecksWithoutStart = [Self.tool.pid]
        let read = ProcessRead(calls: ScriptedProcessCalls(script), personUserID: Fixture.person)
        let facts = try read.facts(of: Self.tool.pid).get()
        #expect(facts.parent == .known(Fixture.launchd))
        #expect(facts.executablePath == Fixture.path("example-tool"))
        // A different short name in the second record still shows a program replaced.
        script.records[Self.tool.pid] = [
            Kernel.record(Self.tool, owner: Fixture.other),
            Kernel.record(Self.tool, owner: Fixture.other, name: "example-other"),
        ]
        let replaced = try ProcessRead(calls: ScriptedProcessCalls(script), personUserID: Fixture.person)
            .facts(of: Self.tool.pid).get()
        #expect(replaced.executablePath == .unknown(.notReported))
    }

    @Test func `a short name whole from one call and cut by the other is the same name, not a new program`() throws {
        // sysctl gives 16 bytes of a short name, the proc_pidinfo records 15.
        var script = Kernel.script(Self.tool)
        script.records[Self.tool.pid] = [
            Kernel.record(Self.tool, owner: Fixture.other, name: "example-daemon-x"),
            Kernel.record(Self.tool, owner: Fixture.other, name: "example-daemon-"),
        ]
        script.rechecksWithoutStart = [Self.tool.pid]
        let facts = try ProcessRead(calls: ScriptedProcessCalls(script), personUserID: Fixture.person)
            .facts(of: Self.tool.pid).get()
        #expect(facts.executablePath == Fixture.path("example-tool"))
        #expect(facts.name == .known(ObservedString("example-daemon-")))
    }

    @Test func `the stated limit: without a start time, a pid handed on with the same owner and parent goes unseen`(
    ) throws {
        // The new process must be of the same other account, with the same parent pid, and the kernel hands out pids
        // in turn, so this needs the pid to come round between the two records of one scan (architecture §16.9,
        // Verify). The test pins the limit as stated, so that a change to it is a decision.
        var script = Kernel.script(Self.tool)
        let next = Fixture.key(Self.tool.pid, started: 9)
        script.records[Self.tool.pid] = [
            Kernel.record(Self.tool, owner: Fixture.other),
            Kernel.record(next, owner: Fixture.other, name: "example-other"),
        ]
        script.rechecksWithoutStart = [Self.tool.pid]
        let calls = ScriptedProcessCalls(script)
        let facts = try ProcessRead(calls: calls, personUserID: Fixture.person).facts(of: Self.tool.pid).get()
        // Read as the old process running another program: its path is not reported for this look.
        #expect(facts.key == Self.tool)
        #expect(facts.executablePath == .unknown(.notReported))
        #expect(calls.keyReads[Self.tool.pid] == 1)
        script.rechecksWithoutStart = []
        #expect(ProcessRead(calls: ScriptedProcessCalls(script), personUserID: Fixture.person)
            .facts(of: Self.tool.pid) == .failure(.gone))
    }

    @Test func `without a start time, a change of owner or parent is checked on the full record: a reuse is gone`() {
        let next = Fixture.key(Self.tool.pid, started: 9)
        // Another account's process replaced by one of another owner; the person's replaced by another account's,
        // whose second record has no start time; another account's replaced by one with another parent.
        let cases = [
            [Kernel.record(Self.tool, owner: Fixture.other), Kernel.record(next, owner: 77)],
            [Kernel.record(Self.tool), Kernel.record(next, owner: Fixture.other)],
            [
                Kernel.record(Self.tool, parent: 30, owner: Fixture.other),
                Kernel.record(next, parent: 31, owner: Fixture.other),
            ],
        ]
        for records in cases {
            var script = Kernel.script(Self.tool)
            script.records[Self.tool.pid] = records
            script.rechecksWithoutStart = [Self.tool.pid]
            let calls = ScriptedProcessCalls(script)
            let read = ProcessRead(calls: calls, personUserID: Fixture.person)
            #expect(read.facts(of: Self.tool.pid) == .failure(.gone))
            #expect(calls.keyReads[Self.tool.pid] == 2)
        }
    }

    @Test func `without a start time, a change of owner or parent the full record confirms is the same process`(
    ) throws {
        // An exec into a program that runs as another account, and a parent that exited, its child given to pid 1.
        var script = Kernel.script(Self.tool)
        script.rechecksWithoutStart = [Self.tool.pid]
        script.records[Self.tool.pid] = [Kernel.record(Self.tool), Kernel.record(Self.tool, owner: Fixture.other)]
        let changed = try ProcessRead(calls: ScriptedProcessCalls(script), personUserID: Fixture.person)
            .facts(of: Self.tool.pid).get()
        #expect(changed.key == Self.tool)
        #expect(changed.ownerUserID == .known(Fixture.other))
        #expect(changed.executablePath == .unknown(.notReported))
        script = Kernel.script(Self.tool, parent: Fixture.key(30, started: 2))
        script.rechecksWithoutStart = [Self.tool.pid]
        script.records[Self.tool.pid] = [
            Kernel.record(Self.tool, parent: 30, owner: Fixture.other),
            Kernel.record(Self.tool, parent: 1, owner: Fixture.other),
        ]
        let orphan = try ProcessRead(calls: ScriptedProcessCalls(script), personUserID: Fixture.person)
            .facts(of: Self.tool.pid).get()
        #expect(orphan.key == Self.tool)
        #expect(orphan.parent == .unknown(.notReported))
        // The full record that fails, or says the process exited, decides as the second record would.
        script.rechecksWithoutStart = [Self.tool.pid]
        for (then, expected) in [
            (Kernel.record(Self.tool, owner: 77, exited: true), ReadFailure.gone),
            (.failure(.refused), .refused),
        ] {
            script.records[Self.tool.pid] = [
                Kernel.record(Self.tool, owner: Fixture.other),
                Kernel.record(Self.tool, owner: 77),
                then,
            ]
            #expect(ProcessRead(calls: ScriptedProcessCalls(script), personUserID: Fixture.person)
                .facts(of: Self.tool.pid) == .failure(expected))
        }
    }
}
