// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightSampling
import Testing

/// The cheaper scan between whole ones: each listed process compared with its last whole read through one cheap
/// record, and read whole only if new or changed.
struct ProcessCompareTests {
    static let shell = Fixture.key(30, started: 2)
    static let tool = Fixture.key(40, started: 3)
    static let daemon = Fixture.key(50, started: 1)
    static let kernel = ProcessKey(pid: 0, startMicroseconds: Fixture.boot)

    /// launchd, its parent the kernel, a shell and a tool of the person's, and a daemon of another account's.
    static func script() -> ScriptedProcessCalls.Script {
        var script = Kernel.script(tool, parent: shell)
        script.pids = .success(PIDList(pids: [1, 30, 40, 50], isComplete: true))
        script.records[0] = [Kernel.record(kernel, parent: 0, owner: Fixture.other, name: "kernel_task")]
        script.records[1] = [Kernel.record(Fixture.launchd, parent: 0, owner: Fixture.other, name: "launchd")]
        script.records[30] = [Kernel.record(shell)]
        script.records[50] = [Kernel.record(daemon, owner: Fixture.other, name: "example-daemon")]
        script.rechecksWithoutStart = [0, 1, 50]
        for pid: Int32 in [1, 30, 50] {
            script.paths[pid] = Kernel.bytes("/opt/example/bin/example-tool")
        }
        script.folders[30] = Kernel.bytes("/Volumes/Projects/example")
        return script
    }

    static func whole(_ script: ScriptedProcessCalls.Script) -> (ProcessRead<ScriptedProcessCalls>, ProcessScan)? {
        let calls = ScriptedProcessCalls(script)
        let read = ProcessRead(calls: calls, personUserID: Fixture.person)
        guard case let .success(scan) = read.scan(comparedWith: nil) else { return nil }
        return (read, scan)
    }

    static func facts(_ scan: ProcessScan) -> [Int32: Result<ProcessFacts, ReadFailure>] {
        Dictionary(uniqueKeysWithValues: scan.list.processes.map { ($0.pid, $0.facts) })
    }

    @Test func `an unchanged process keeps its whole read's facts, with one cheap record and no path or folder`(
    ) throws {
        let calls = ScriptedProcessCalls(Self.script())
        let read = ProcessRead(calls: calls, personUserID: Fixture.person)
        let first = try read.scan(comparedWith: nil).get()
        #expect(first.readWhole == 4)
        #expect(first.baseline.count == 4)
        let paths = calls.pathReads
        let keys = calls.keyReads
        let folders = calls.folderAsks
        let second = try read.scan(comparedWith: first.baseline).get()
        #expect(second.list == first.list)
        #expect(second.readWhole == 0)
        #expect(second.unchanged == 4)
        #expect(second.baseline == first.baseline)
        #expect(calls.pathReads == paths)
        #expect(calls.keyReads == keys)
        #expect(calls.folderAsks == folders)
        // Other accounts' processes are compared on the short record; the person's on the long one.
        #expect(calls.shortRecords == 2)
    }

    @Test func `a whole scan of the same processes gives the same list as a comparison`() throws {
        guard let (read, first) = Self.whole(Self.script()) else {
            Issue.record("The whole scan failed")
            return
        }
        let compared = try read.scan(comparedWith: first.baseline).get()
        let again = try read.scan(comparedWith: nil).get()
        #expect(compared.list == again.list)
    }

    @Test func `a new pid, and a changed process of either account, are read whole`() throws {
        let calls = ScriptedProcessCalls(Self.script())
        let read = ProcessRead(calls: calls, personUserID: Fixture.person)
        let first = try read.scan(comparedWith: nil).get()
        let reused = Fixture.key(40, started: 9)
        let child = Fixture.key(60, started: 4)
        calls.change { script in
            script.pids = .success(PIDList(pids: [1, 30, 40, 50, 60], isComplete: true))
            // The tool's pid went to a new process of the person's: the start time differs.
            script.records[40] = [Kernel.record(reused, parent: 30)]
            // The shell ran another program: its short name changed.
            script.records[30] = [Kernel.record(Self.shell, name: "example-other")]
            script.paths[30] = Kernel.bytes("/opt/example/bin/example-other")
            // The daemon was handed to launchd: its parent's pid changed.
            script.records[50] = [Kernel.record(Self.daemon, parent: 0, owner: Fixture.other, name: "example-daemon")]
            script.records[60] = [Kernel.record(child, parent: 30)]
            script.paths[60] = Kernel.bytes("/opt/example/bin/example-tool")
            script.folders[60] = Kernel.bytes("/Volumes/Projects/example")
        }
        let second = try read.scan(comparedWith: first.baseline).get()
        let facts = Self.facts(second)
        #expect(second.readWhole == 4)
        #expect(second.unchanged == 1)
        #expect((try? facts[40]?.get())?.key == reused)
        #expect((try? facts[30]?.get())?.executablePath == .known(ObservedString("/opt/example/bin/example-other")))
        #expect((try? facts[50]?.get())?.parent == .known(Self.kernel))
        #expect((try? facts[60]?.get())?.parent == .known(Self.shell))
        #expect(second.baseline.count == 5)
    }

    @Test func `an exited or gone process is gone with no whole read; an unlisted pid leaves the baseline`() throws {
        let calls = ScriptedProcessCalls(Self.script())
        let read = ProcessRead(calls: calls, personUserID: Fixture.person)
        let first = try read.scan(comparedWith: nil).get()
        calls.change { script in
            script.pids = .success(PIDList(pids: [1, 30, 40], isComplete: true))
            script.records[40] = [Kernel.record(Self.tool, parent: 30, exited: true)]
            script.records[30] = [.failure(.gone)]
        }
        let keys = calls.keyReads
        let second = try read.scan(comparedWith: first.baseline).get()
        let facts = Self.facts(second)
        #expect(facts[40] == .failure(.gone))
        #expect(facts[30] == .failure(.gone))
        #expect(calls.keyReads == keys)
        #expect(second.baseline.count == 1)
        #expect(second.list.processes.map(\.pid) == [1, 30, 40])
    }

    @Test func `a process read in part is read whole again at the next comparison`() throws {
        var script = Self.script()
        script.paths[50] = .failure(.notSupported)
        let calls = ScriptedProcessCalls(script)
        let read = ProcessRead(calls: calls, personUserID: Fixture.person)
        let first = try read.scan(comparedWith: nil).get()
        #expect(first.baseline.count == 3)
        calls.change { $0.paths[50] = Kernel.bytes("/opt/example/bin/example-daemon") }
        let second = try read.scan(comparedWith: first.baseline).get()
        #expect(second.readWhole == 1)
        #expect((try? Self.facts(second)[50]?.get())?.executablePath
            == .known(ObservedString("/opt/example/bin/example-daemon")))
        #expect(try read.scan(comparedWith: second.baseline).get().readWhole == 0)
    }

    @Test func `a process a comparison read whole in part is read whole again at the next one`() throws {
        let calls = ScriptedProcessCalls(Self.script())
        let read = ProcessRead(calls: calls, personUserID: Fixture.person)
        let first = try read.scan(comparedWith: nil).get()
        // The daemon runs another program, whose path cannot be read at first.
        calls.change { script in
            script.records[50] = [Kernel.record(Self.daemon, owner: Fixture.other, name: "example-other")]
            script.paths[50] = .failure(.notSupported)
        }
        let changed = try read.scan(comparedWith: first.baseline).get()
        #expect(changed.readWhole == 1)
        #expect((try? Self.facts(changed)[50]?.get())?.executablePath == .unknown(.notReported))
        calls.change { $0.paths[50] = Kernel.bytes("/opt/example/bin/example-other") }
        let next = try read.scan(comparedWith: changed.baseline).get()
        #expect(next.readWhole == 1)
        #expect((try? Self.facts(next)[50]?.get())?.executablePath
            == .known(ObservedString("/opt/example/bin/example-other")))
    }

    @Test func `a comparison holds the list to the same rule: no reader's process, no list`() throws {
        let calls = ScriptedProcessCalls(Self.script())
        let read = ProcessRead(calls: calls, personUserID: Fixture.person)
        let first = try read.scan(comparedWith: nil).get()
        calls.change { $0.pids = .success(PIDList(pids: [30, 40], isComplete: true)) }
        #expect(read.scan(comparedWith: first.baseline) == .failure(.notSupported))
        calls.change { $0.pids = .failure(.refused) }
        #expect(read.scan(comparedWith: first.baseline) == .failure(.refused))
    }

    @Test func `the stated limit: another account's pid reused alike is the old process until a whole scan`() throws {
        let calls = ScriptedProcessCalls(Self.script())
        let read = ProcessRead(calls: calls, personUserID: Fixture.person)
        let first = try read.scan(comparedWith: nil).get()
        let reused = Fixture.key(50, started: 7)
        calls.change { $0.records[50] = [Kernel.record(reused, owner: Fixture.other, name: "example-daemon")] }
        // Same owner, parent's pid and short name, and no start time in the short record: taken for the old process.
        let compared = try read.scan(comparedWith: first.baseline).get()
        #expect((try? Self.facts(compared)[50]?.get())?.key == Self.daemon)
        // The next whole scan reads the new key.
        let whole = try read.scan(comparedWith: nil).get()
        #expect((try? Self.facts(whole)[50]?.get())?.key == reused)
        // The person's own process reused alike is caught at once: its long record has the start time.
        let mine = Fixture.key(30, started: 8)
        calls.change { $0.records[30] = [Kernel.record(mine)] }
        let caught = try read.scan(comparedWith: whole.baseline).get()
        #expect((try? Self.facts(caught)[30]?.get())?.key == mine)
    }
}
