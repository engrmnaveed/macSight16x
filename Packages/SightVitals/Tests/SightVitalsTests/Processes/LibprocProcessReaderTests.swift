// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore
@testable import SightVitals
import Testing

/// The live reader on this Mac. Only what holds on every Mac is asserted, since continuous integration runs on a
/// virtual Mac: the test's own process is readable, and the counts add up.
struct LibprocProcessReaderTests {
    @Test func `an executable path must be complete UTF-8 within the returned length`() {
        let bytes = Array("/bin/é".utf8) + [0, 0xFF, 0]
        let length = Int32(bytes.count - 3)
        guard case let .found(path) = LibprocSystem.executablePath(in: bytes, length: length) else {
            Issue.record("A complete path was refused")
            return
        }
        #expect(path == "/bin/é")
        // Ending inside the last character must neither repair the path nor borrow the next byte.
        guard case .failed = LibprocSystem.executablePath(in: bytes, length: length - 1) else {
            Issue.record("A truncated path was accepted")
            return
        }
        guard case .failed = LibprocSystem.executablePath(in: [47, 0xFF, 97, 0, 0], length: 3) else {
            Issue.record("A path with an invalid byte was accepted")
            return
        }
    }

    @Test func `a pass reads this process, with its key, path and counters`() async throws {
        let reader = LibprocProcessReader()
        let pass = try await reader.read()
        let own = try #require(pass.processes.first { $0.key.pid == getpid() })
        #expect(try own.key == (Self.keyFromSysctl()))
        #expect(own.path.isKnown)
        #expect(own.cpuTime > 0)
        #expect(own.footprint > 0)
        #expect(pass.coverage.read == pass.processes.count)
        #expect(pass.coverage.listed > pass.coverage.read)
        #expect(pass.scope == (geteuid() == 0 ? .allProcesses : .sameUser))
        #expect(pass.coreTicks.isKnown)
        #expect(reader.heldProcesses <= pass.processes.count)
    }

    /// Over a made-up process list: the names and paths it keeps from one pass to the next go too, and the next pass
    /// looks them up again.
    @Test func `told to forget, the reader holds no process until its next pass`() async throws {
        let system = ScriptedProcessSystem()
        system.add(10)
        system.add(11)
        let reader = LibprocProcessReader(system: system, user: ScriptedProcessSystem.user)
        _ = try await reader.read()
        #expect(reader.heldProcesses == 2)
        reader.forget()
        #expect(reader.heldProcesses == 0)
        let next = try await reader.read()
        #expect(next.processes.count == 2)
        #expect(reader.heldProcesses == 2)
    }

    @Test func `two passes give this process a CPU rate`() async throws {
        let reader = LibprocProcessReader()
        let first = try await reader.read()
        var spin = 0.0
        let until = ContinuousClock.now.advanced(by: .milliseconds(50))
        while ContinuousClock.now < until {
            spin += 1
        }
        #expect(spin > 0)
        let second = try await reader.read()
        let snapshot = ProcessSnapshotBuilder.snapshot(
            previous: first,
            current: second,
            context: SampleContext(time: .now, sincePrevious: .milliseconds(50), isContinuous: true)
        )
        let key = try #require(second.processes.first { $0.key.pid == getpid() }?.key)
        let own = try #require(snapshot.process(key))
        guard case let .known(cores) = own.cpu else {
            Issue.record("No CPU rate for this process")
            return
        }
        #expect(cores > 0)
    }

    /// This process's key, made from the start time `sysctl` gives (`KERN_PROC_PID`), which every provider can read
    /// for every process. The two must agree, so the same process gets the same key from any provider.
    static func keyFromSysctl() throws -> ProcessKey {
        var name: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.size
        try #require(sysctl(&name, UInt32(name.count), &info, &size, nil, 0) == 0)
        let start = info.kp_proc.p_un.__p_starttime
        return ProcessKey(pid: getpid(), startSeconds: Int64(start.tv_sec), microseconds: start.tv_usec)
    }
}
