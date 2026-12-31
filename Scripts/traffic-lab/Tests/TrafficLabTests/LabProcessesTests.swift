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
        let failure = Mutex<ReadFailure?>(nil)
        let calls = Mutex(0)

        func readProcess(_ pid: Int32) -> ProcessReading {
            calls.withLock { $0 += 1 }
            if let error = failure.withLock({ $0 }) {
                return ProcessReading(pid: pid, facts: .failure(error))
            }
            return ProcessReading(pid: pid, facts: .success(ProcessFacts(
                key: key, parent: .unknown(.notReported), ownerUserID: .unknown(.notReported),
                executablePath: .unknown(.notReported), name: .unknown(.notReported),
                workingDirectory: .unknown(.notReported)
            )))
        }

        func readChildren(of _: ProcessKey) -> Result<[Int32], ReadFailure> {
            .success([])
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
        #expect(try lab.readProcessList().get().processes.isEmpty)
        reader.failure.withLock { $0 = nil }
        let found = try lab.readProcessList().get().processes
        #expect(try found.map { try $0.facts.get().key } == [reader.key])
        reader.failure.withLock { $0 = .gone }
        #expect(try lab.readProcessList().get().processes.isEmpty)
        #expect(try lab.readProcessList().get().processes.isEmpty)
        #expect(reader.calls.withLock { $0 } == 4)
    }
}
