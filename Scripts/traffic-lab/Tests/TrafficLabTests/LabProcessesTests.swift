// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightSampling
import Synchronization
import Testing
@testable import TrafficLab

/// A process whose parent has gone. No list of children will turn it up again.
struct LabProcessesTests {
    private final class Reader: ProcessReader {
        let key = ProcessKey(pid: 42, startMicroseconds: 100)
        let start = Mutex<Int64>(100)
        let duringLook = Mutex<(@Sendable () -> Void)?>(nil)
        let failure = Mutex<ReadFailure?>(nil)
        let calls = Mutex(0)

        func readProcess(_ pid: Int32) -> ProcessReading {
            calls.withLock { $0 += 1 }
            if let error = failure.withLock({ $0 }) {
                return ProcessReading(pid: pid, facts: .failure(error))
            }
            let key = ProcessKey(pid: pid, startMicroseconds: start.withLock { $0 })
            return ProcessReading(pid: pid, facts: .success(ProcessFacts(
                key: key, parent: .unknown(.notReported), ownerUserID: .unknown(.notReported),
                executablePath: .unknown(.notReported), name: .unknown(.notReported),
                workingDirectory: .unknown(.notReported)
            )))
        }

        func readChildren(of _: ProcessKey) -> Result<[Int32], ReadFailure> {
            duringLook.withLock { $0 }?()
            return .success([])
        }

        func readProcessList() -> Result<ProcessList, ReadFailure> {
            Issue.record("The lab asked for the system's list")
            return .failure(.refused)
        }

        func scanProcesses(comparedWith _: ProcessBaseline?) -> Result<ProcessScan, ReadFailure> {
            Issue.record("The lab asked for the system's list")
            return .failure(.refused)
        }
    }

    @Test func `a process missed at one look is asked again until it is gone`() throws {
        let reader = Reader()
        let lab = LabProcesses(live: reader, root: reader.key.pid)
        reader.failure.withLock { $0 = .refused }
        let missed = try lab.readProcessList().get()
        #expect(missed.processes == [ProcessReading(pid: reader.key.pid, facts: .failure(.refused))])
        reader.failure.withLock { $0 = nil }
        let found = try lab.readProcessList().get().processes
        #expect(try found.map { try $0.facts.get().key } == [reader.key])
        reader.failure.withLock { $0 = .gone }
        #expect(try lab.readProcessList().get().processes.isEmpty)
        #expect(try lab.readProcessList().get().processes.isEmpty)
        #expect(reader.calls.withLock { $0 } == 4)
    }

    @Test func `a reused number drops the old key and does not admit the new process`() throws {
        let reader = Reader()
        let lab = LabProcesses(live: reader, root: reader.key.pid)
        reader.start.withLock { $0 += 1 }
        #expect(try lab.readProcessList().get().processes.isEmpty)
        #expect(try lab.readProcessList().get().processes.isEmpty)
        #expect(reader.calls.withLock { $0 } == 2)
    }

    @Test func `a process added during a look is still known at the next`() throws {
        let reader = Reader()
        let lab = LabProcesses(live: reader, root: reader.key.pid)
        reader.duringLook.withLock { $0 = { [weak lab] in _ = lab?.add(43) } }
        _ = try lab.readProcessList().get()
        reader.duringLook.withLock { $0 = nil }
        let next = try lab.readProcessList().get()
        #expect(next.processes.map(\.pid) == [43, 42])
    }
}
