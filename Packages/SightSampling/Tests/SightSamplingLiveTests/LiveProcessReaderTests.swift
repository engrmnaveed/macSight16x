// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore
import SightSampling
@testable import SightSamplingLive
import Testing

/// Records an issue when `holds` is false, naming only what was checked: never a value read from this Mac, so a
/// failure prints no pid, path, owner or signature.
func expectQuietly(_ holds: Bool, _ what: Comment, sourceLocation: SourceLocation = #_sourceLocation) {
    if !holds {
        Issue.record(what, sourceLocation: sourceLocation)
    }
}

/// The live process reader on this Mac. It looks only at the test process, its parent chain and processes the test
/// starts, and asserts shapes and relations; a failure names what was checked, never what was read. Each test that
/// starts a process stops it. The time limit only ends a wait for what never comes.
@Suite(.tags(.live), .timeLimit(.minutes(10)))
struct LiveProcessReaderTests {
    static let person = LiveProcessReader.currentUserID
    static let reader = LiveProcessReader(personUserID: person)

    static func facts(_ pid: Int32) -> ProcessFacts? {
        try? reader.readProcess(pid).facts.get()
    }

    static func path(_ text: String) -> Observed<ObservedString> {
        .known(ObservedString(text))
    }

    @Test func `the test process is listed and read whole, with the key both start-time calls give`() {
        guard case let .success(list) = Self.reader.readProcessList(), let tested = Self.facts(getpid()) else {
            Issue.record("The list, or the test process, could not be read")
            return
        }
        expectQuietly(list.isComplete, "the list is whole")
        let limit = LiveProcessCalls.maximumProcesses() ?? 0
        expectQuietly(limit > 0 && list.processes.count <= limit, "the list fits the system's limit on processes")
        let listed = list.processes.first { $0.pid == getpid() }
        expectQuietly((try? listed?.facts.get())?.key == tested.key, "the list holds the test process under its key")
        expectQuietly(tested.ownerUserID == .known(Self.person), "the owner is the person, read with the key")
        expectQuietly(tested.executablePath != .unknown(.notReported), "the path is read")
        expectQuietly(tested.name != .unknown(.notReported), "the short name is read")
        expectQuietly(tested.workingDirectory != .unknown(.notReported), "the working folder of the person's is read")
        // **Verify** (actors-and-agents §2, plan §9): both start-time calls give the same microseconds.
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        expectQuietly(proc_pidinfo(getpid(), PROC_PIDTBSDINFO, 0, &info, size) == size, "the long record is read")
        let other = ProcessKey(
            pid: getpid(),
            startSeconds: Int64(info.pbi_start_tvsec),
            microseconds: Int32(clamping: info.pbi_start_tvusec)
        )
        expectQuietly(other == tested.key, "both start-time calls give the same key")
    }

    @Test func `the parent chain reaches launchd, each parent started strictly before its child`() {
        guard var child = Self.facts(getpid()) else {
            Issue.record("The test process could not be read")
            return
        }
        var steps = 0
        while child.key.pid != 1, steps < 64 {
            guard case let .known(parentKey) = child.parent, let parent = Self.facts(parentKey.pid) else {
                Issue.record("A parent on the chain was not reported, or could not be read")
                return
            }
            expectQuietly(parent.key == parentKey, "the parent read is the one the child named")
            // **Verify** (actors-and-agents §2): a parent's start time is strictly earlier than its child's.
            expectQuietly(parent.key.startMicroseconds < child.key.startMicroseconds, "a parent started first")
            if parent.ownerUserID != .known(Self.person) {
                expectQuietly(parent.workingDirectory == .unknown(.notCovered), "no other account's folder is read")
            }
            child = parent
            steps += 1
        }
        expectQuietly(child.key.pid == 1, "the chain reaches pid 1")
    }

    @Test func `a child the test starts is read with the test process as its parent, and is gone once reaped`(
    ) async throws {
        let tested = try #require(Self.facts(getpid()))
        let child = try ChildProcess("/bin/sleep", [ChildProcess.outlastingTheTest])
        defer { child.stop() }
        let started = await eventually { Self.facts(child.pid)?.executablePath == Self.path("/bin/sleep") }
        expectQuietly(started, "the child runs its program")
        guard let facts = Self.facts(child.pid) else {
            Issue.record("The child could not be read")
            return
        }
        expectQuietly(facts.parent == .known(tested.key), "its parent is the test process, read in one step")
        expectQuietly(facts.ownerUserID == .known(Self.person), "it runs as the person")
        expectQuietly(facts.name == Self.path("sleep"), "its short name is read")
        expectQuietly(facts.workingDirectory != .unknown(.notReported), "its working folder is read")
        expectQuietly(facts.key.startMicroseconds > tested.key.startMicroseconds, "it started after its parent")
        let children = (try? Self.reader.readChildren(of: tested.key).get()) ?? []
        expectQuietly(children.contains(child.pid), "it is among the test process's children")
        child.stop()
        let after = Self.reader.readProcess(child.pid).facts
        expectQuietly(after == .failure(.gone) || (try? after.get())?.key != facts.key, "once reaped it is gone")
    }

    @Test func `a zombie reads gone at every read, though one call still finds its record`() async throws {
        let child = try ChildProcess("/bin/sh", ["-c", "read line"])
        defer { child.stop() }
        let key = try #require(await Self.readable(child.pid))
        child.send("go")
        await expectQuietly(child.waitUntilExitedNotReaped(), "the child exited and was not reaped")
        // The calls disagree: sysctl still finds the record, which says it exited; the others find no process.
        let record = LiveProcessCalls().kernelRecord(of: child.pid)
        expectQuietly((try? record.get())?.hasExited == true, "the sysctl record of a zombie says it exited")
        let recheck = LiveProcessCalls().recheck(of: child.pid)
        expectQuietly(recheck == .failure(.gone) || (try? recheck.get())?.hasExited == true, "the recheck says gone")
        for _ in 0 ..< 5 {
            expectQuietly(Self.reader.readProcess(child.pid).facts == .failure(.gone), "a zombie reads gone")
            expectQuietly(Self.reader.readChildren(of: key) == .failure(.gone), "a zombie has no children to list")
            expectQuietly(LiveSigningReader().readSigning(of: key) == .failure(.gone), "a zombie has no signature")
        }
        if case let .success(list) = Self.reader.readProcessList() {
            let listed = list.processes.filter { $0.pid == child.pid }
            expectQuietly(listed.allSatisfy { $0.facts == .failure(.gone) }, "a zombie in the list reads gone")
        }
        child.reap()
    }

    @Test func `a program replaced by exec keeps its key, and its new path is read`() async throws {
        let script = "read line; exec /bin/sleep \(ChildProcess.outlastingTheTest)"
        let child = try ChildProcess("/bin/sh", ["-c", script])
        defer { child.stop() }
        let key = try #require(await Self.readable(child.pid))
        child.send("go")
        let replaced = await eventually { Self.facts(child.pid)?.executablePath == Self.path("/bin/sleep") }
        expectQuietly(replaced, "the child replaced its program")
        // **Verify** (actors-and-agents §2): exec keeps the start time, so the process keeps its key.
        expectQuietly(Self.facts(child.pid)?.key == key, "the key is the same after exec")
        expectQuietly(Self.facts(child.pid)?.name == Self.path("sleep"), "the new short name is read")
    }

    @Test func `a process whose parent exits is given to pid 1 by the time the parent is a zombie`() async throws {
        let script = "/bin/sleep \(ChildProcess.outlastingTheTest) & read line"
        let shell = try ChildProcess("/bin/sh", ["-c", script])
        defer { shell.stop() }
        let shellKey = try #require(await Self.readable(shell.pid))
        var grandchild: Int32?
        _ = await eventually {
            grandchild = (try? Self.reader.readChildren(of: shellKey).get())?.first {
                Self.facts($0)?.executablePath == Self.path("/bin/sleep")
            }
            return grandchild != nil
        }
        let pid = try #require(grandchild)
        let before = try #require(Self.facts(pid))
        defer {
            if Self.facts(pid)?.key == before.key {
                kill(pid, SIGKILL)
            }
        }
        expectQuietly(before.parent == .known(shellKey), "the grandchild's parent is the shell")
        shell.send("go")
        await expectQuietly(shell.waitUntilExitedNotReaped(), "the shell exited and was not reaped")
        // **Verify** (actors-and-agents §2): the orphan's parent is pid 1 at once, while its old parent is a zombie.
        let record = try? LiveProcessCalls().record(of: pid).get()
        expectQuietly(record?.parentPID == 1, "the orphan's parent is pid 1")
        let launchd = Self.facts(1).map { Observed<ProcessKey>.known($0.key) }
        expectQuietly(launchd != nil && Self.facts(pid)?.parent == launchd, "the reader names pid 1 as its parent")
    }

    @Test func `no process on a pid reads gone from every call, sysctl's empty answer among them`() {
        // No process holds this pid: the kernel's pids stay below 100,000 (`PID_MAX`). sysctl answers such a pid with
        // success and nothing written.
        let none = Int32.max
        let calls = LiveProcessCalls()
        expectQuietly(calls.kernelRecord(of: none) == .failure(.gone), "sysctl's empty answer is gone, not refused")
        expectQuietly(calls.record(of: none) == .failure(.gone), "the first record says gone")
        expectQuietly(calls.recheck(of: none) == .failure(.gone), "the second record says gone")
        expectQuietly(Self.reader.readProcess(none).facts == .failure(.gone), "the reader says gone")
    }

    @Test(.enabled(if: geteuid() != 0))
    func `a read the system refuses reads as refused`() {
        // pid 1 runs as root: an ordinary account may not read its working folder (EPERM).
        expectQuietly(LiveProcessCalls().workingDirectory(of: 1) == .failure(.refused), "EPERM reads as refused")
    }

    /// The key of a process the test started, once it can be read, or `nil` if it never can.
    static func readable(_ pid: Int32) async -> ProcessKey? {
        var key: ProcessKey?
        _ = await eventually {
            key = facts(pid)?.key
            return key != nil
        }
        return key
    }
}
