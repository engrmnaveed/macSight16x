// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightSampling
import Testing

/// The rules that make one reading of a process from the system's calls, on scripted calls.
struct ProcessReadTests {
    static let tool = Fixture.key(40, started: 3)

    static func read(_ script: ScriptedProcessCalls
        .Script) -> (ProcessRead<ScriptedProcessCalls>, ScriptedProcessCalls)
    {
        let calls = ScriptedProcessCalls(script)
        return (ProcessRead(calls: calls, personUserID: Fixture.person), calls)
    }

    // MARK: - What a reading holds

    @Test func `a process of the person's: its key, parent, owner, path, name and working folder`() throws {
        let (read, calls) = Self.read(Kernel.script(Self.tool))
        let facts = try read.facts(of: Self.tool.pid).get()
        var expected = Fixture.facts(Self.tool, parent: Fixture.launchd)
        expected.programIdentifier = .known(ScriptedProcessCalls.build)
        #expect(facts == expected)
        #expect(calls.folderAsks == [Self.tool.pid])
    }

    @Test func `another account's process: its working folder is not covered, and not asked for`() throws {
        var script = Kernel.script(Self.tool)
        script.records[Self.tool.pid] = [Kernel.record(Self.tool, owner: Fixture.other)]
        let (read, calls) = Self.read(script)
        let facts = try read.facts(of: Self.tool.pid).get()
        #expect(facts.ownerUserID == .known(Fixture.other))
        #expect(facts.workingDirectory == .unknown(.notCovered))
        #expect(calls.folderAsks.isEmpty)
    }

    @Test func `the list reads every pid listed, and says whether it was cut`() {
        var script = Kernel.script(Self.tool)
        script.pids = .success(PIDList(pids: [1, Self.tool.pid, 77], isComplete: false))
        let (read, _) = Self.read(script)
        guard case let .success(list) = read.list() else {
            Issue.record("The list was not read")
            return
        }
        #expect(list.processes.map(\.pid) == [1, Self.tool.pid, 77])
        #expect(list.processes.last?.facts == .failure(.gone))
        #expect(!list.isComplete)
        script.pids = .failure(.refused)
        #expect(Self.read(script).0.list() == .failure(.refused))
    }

    @Test func `an empty list, or one without the reader's own process, is a failed read and never whole`() {
        // Read as whole, such a list would end every process the stream holds.
        var script = Kernel.script(Self.tool)
        script.readerPID = Self.tool.pid
        for complete in [true, false] {
            script.pids = .success(PIDList(pids: [], isComplete: complete))
            #expect(Self.read(script).0.list() == .failure(.notSupported))
            script.pids = .success(PIDList(pids: [1, 77], isComplete: complete))
            #expect(Self.read(script).0.list() == .failure(.notSupported))
        }
        script.pids = .success(PIDList(pids: [1, Self.tool.pid], isComplete: true))
        #expect((try? Self.read(script).0.list().get())?.processes.count == 2)
    }

    // MARK: - Gone only when the process has exited

    @Test func `no process on the pid reads gone`() {
        let (read, _) = Self.read(Kernel.script(Self.tool))
        #expect(read.process(99).facts == .failure(.gone))
    }

    @Test func `a zombie reads gone at every read, whatever another call says of it`() {
        var script = Kernel.script(Self.tool)
        script.records[Self.tool.pid] = [Kernel.record(Self.tool, exited: true)]
        let (read, _) = Self.read(script)
        for _ in 0 ..< 3 {
            #expect(read.facts(of: Self.tool.pid) == .failure(.gone))
            #expect(read.executablePath(of: Self.tool) == .failure(.gone))
            #expect(read.children(of: Self.tool) == .failure(.gone))
        }
    }

    @Test func `a process that exits while it is read reads gone`() {
        var script = Kernel.script(Self.tool)
        script.records[Self.tool.pid] = [Kernel.record(Self.tool), Kernel.record(Self.tool, exited: true)]
        #expect(Self.read(script).0.facts(of: Self.tool.pid) == .failure(.gone))
        script.records[Self.tool.pid] = [Kernel.record(Self.tool), .failure(.gone)]
        #expect(Self.read(script).0.facts(of: Self.tool.pid) == .failure(.gone))
    }

    @Test func `a pid that went to another process while it was read reads gone`() {
        var script = Kernel.script(Self.tool)
        let reused = Fixture.key(Self.tool.pid, started: 9)
        script.records[Self.tool.pid] = [Kernel.record(Self.tool), Kernel.record(reused)]
        #expect(Self.read(script).0.facts(of: Self.tool.pid) == .failure(.gone))
    }

    @Test func `a process still there whose path call fails is identified, with its path not reported`() throws {
        for failure in ReadFailure.allCases {
            var script = Kernel.script(Self.tool)
            script.paths[Self.tool.pid] = .failure(failure)
            let facts = try Self.read(script).0.facts(of: Self.tool.pid).get()
            #expect(facts.key == Self.tool)
            #expect(facts.executablePath == .unknown(.notReported))
            #expect(facts.name == .known(ObservedString("example-tool")))
        }
    }

    // MARK: - Refused only when the key could not be read

    @Test func `a record that is refused or not supported leaves the process unidentified, with why`() {
        for failure in [ReadFailure.refused, .notSupported] {
            var script = Kernel.script(Self.tool)
            script.records[Self.tool.pid] = [.failure(failure)]
            #expect(Self.read(script).0.facts(of: Self.tool.pid) == .failure(failure))
            script.records[Self.tool.pid] = [Kernel.record(Self.tool), .failure(failure)]
            #expect(Self.read(script).0.facts(of: Self.tool.pid) == .failure(failure))
        }
    }

    @Test func `a working folder that is refused leaves only that fact not reported`() throws {
        var script = Kernel.script(Self.tool)
        script.folders[Self.tool.pid] = .failure(.refused)
        let facts = try Self.read(script).0.facts(of: Self.tool.pid).get()
        #expect(facts.workingDirectory == .unknown(.notReported))
        #expect(facts.executablePath == Fixture.path("example-tool"))
    }

    @Test func `a record of another pid is not supported`() {
        var script = Kernel.script(Self.tool)
        script.records[Self.tool.pid] = [Kernel.record(Fixture.key(41, started: 3))]
        #expect(Self.read(script).0.facts(of: Self.tool.pid) == .failure(.notSupported))
    }

    // MARK: - The parent's key in one step

    @Test func `a parent re-parented away during the read is not reported`() throws {
        var script = Kernel.script(Self.tool, parent: Fixture.key(30, started: 2))
        script.records[Self.tool.pid] = [Kernel.record(Self.tool, parent: 30), Kernel.record(Self.tool, parent: 1)]
        let facts = try Self.read(script).0.facts(of: Self.tool.pid).get()
        #expect(facts.parent == .unknown(.notReported))
    }

    @Test func `a parent that has exited, or cannot be read, is not reported`() throws {
        let parent = Fixture.key(30, started: 2)
        for record in [Kernel.record(parent, exited: true), .failure(.gone), .failure(.refused)] {
            var script = Kernel.script(Self.tool, parent: parent)
            script.records[parent.pid] = [record]
            let facts = try Self.read(script).0.facts(of: Self.tool.pid).get()
            #expect(facts.parent == .unknown(.notReported))
        }
    }

    @Test func `a process that names itself as its parent has no parent reported`() throws {
        let kernel = Fixture.key(0, started: 0)
        var script = Kernel.script(kernel)
        script.records[0] = [Kernel.record(kernel, parent: 0, owner: Fixture.other, name: "example-kernel")]
        let facts = try Self.read(script).0.facts(of: 0).get()
        #expect(facts.parent == .unknown(.notReported))
    }

    @Test func `launchd's parent is the process on pid 0`() throws {
        let kernel = Fixture.key(0, started: 0)
        var script = Kernel.script(Self.tool)
        script.records[0] = [Kernel.record(kernel, parent: 0, owner: Fixture.other, name: "example-kernel")]
        script.records[1] = [Kernel.record(Fixture.launchd, parent: 0, owner: Fixture.other, name: "launchd")]
        let facts = try Self.read(script).0.facts(of: 1).get()
        #expect(facts.parent == .known(kernel))
    }

    // MARK: - A program replaced during the read

    @Test func `a change of short name between the two records leaves the path and folder not reported`() throws {
        var script = Kernel.script(Self.tool)
        script.records[Self.tool.pid] = [Kernel.record(Self.tool), Kernel.record(Self.tool, name: "example-other")]
        let facts = try Self.read(script).0.facts(of: Self.tool.pid).get()
        #expect(facts.executablePath == .unknown(.notReported))
        #expect(facts.workingDirectory == .unknown(.notReported))
        #expect(facts.name == .known(ObservedString("example-other")))
    }

    @Test func `a change of owner between the two records gives the later owner, and no path`() throws {
        var script = Kernel.script(Self.tool)
        script.records[Self.tool.pid] = [Kernel.record(Self.tool), Kernel.record(Self.tool, owner: Fixture.other)]
        let facts = try Self.read(script).0.facts(of: Self.tool.pid).get()
        #expect(facts.ownerUserID == .known(Fixture.other))
        #expect(facts.executablePath == .unknown(.notReported))
    }

    // MARK: - The program's identifier

    @Test func `the program's identifier is read just before its path, and for the person's processes only`() throws {
        let (read, calls) = Self.read(Kernel.script(Self.tool))
        #expect(try read.facts(of: Self.tool.pid).get().programIdentifier == .known(ScriptedProcessCalls.build))
        #expect(try read.facts(of: 1).get().programIdentifier == .unknown(.notCovered))
        #expect(calls.programReads == [.identifier(Self.tool.pid), .path(Self.tool.pid), .path(1)])
    }

    @Test func `the identifier is known beside no path at all, not beside one that says nothing`() throws {
        var script = Kernel.script(Self.tool)
        script.paths[Self.tool.pid] = .failure(.notSupported)
        let gone = try Self.read(script).0.facts(of: Self.tool.pid).get()
        #expect(gone.programIdentifier == .known(ScriptedProcessCalls.build))
        // A path that is not text: the program lies somewhere, and not where it was read before.
        script.paths[Self.tool.pid] = .success([0x2F, 0xFF, 0xFE])
        let notText = try Self.read(script).0.facts(of: Self.tool.pid).get()
        #expect(notText.programIdentifier == .unknown(.notReported))
        // A program replaced while it was read: either may be the one the identifier is of.
        script.paths[Self.tool.pid] = .failure(.notSupported)
        script.records[Self.tool.pid] = [Kernel.record(Self.tool), Kernel.record(Self.tool, name: "example-other")]
        let replaced = try Self.read(script).0.facts(of: Self.tool.pid).get()
        #expect(replaced.programIdentifier == .unknown(.notReported))
    }

    // MARK: - Children and the path the signing reader uses

    @Test func `children are listed only for this very process, before and after`() {
        var script = Kernel.script(Self.tool)
        script.children[Self.tool.pid] = .success([0, 41, 42, -1])
        #expect(Self.read(script).0.children(of: Self.tool) == .success([41, 42]))
        #expect(Self.read(script).0.children(of: Fixture.key(Self.tool.pid, started: 9)) == .failure(.gone))
        script.records[Self.tool.pid] = [
            Kernel.record(Self.tool),
            Kernel.record(Fixture.key(Self.tool.pid, started: 9)),
        ]
        #expect(Self.read(script).0.children(of: Self.tool) == .failure(.gone))
        script.records[Self.tool.pid] = [Kernel.record(Self.tool)]
        script.children[Self.tool.pid] = .failure(.refused)
        #expect(Self.read(script).0.children(of: Self.tool) == .failure(.refused))
    }

    @Test func `the path for a signature is the same text the process's facts carry`() throws {
        let (read, _) = Self.read(Kernel.script(Self.tool))
        let facts = try read.facts(of: Self.tool.pid).get()
        #expect(try facts.executablePath == .known(read.executablePath(of: Self.tool).get()))
        #expect(read.executablePath(of: Fixture.key(Self.tool.pid, started: 9)) == .failure(.gone))
        var script = Kernel.script(Self.tool)
        script.paths[Self.tool.pid] = .success([0x2F, 0xFF, 0xFE])
        #expect(Self.read(script).0.executablePath(of: Self.tool) == .failure(.notSupported))
    }
}
