// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightSampling
import Synchronization
import Testing

/// A shell's children as the system lists them: those running, and those that have exited but that the shell has not
/// reaped yet, which are still listed and read gone. Counts every read of one process.
final class ReapingShell: ProcessReader {
    let shell: ProcessKey
    private let state: Mutex<(running: [ProcessFacts], exited: Set<Int32>, reads: [Int32: Int])>

    init(shell: ProcessKey, running: [ProcessFacts] = [], exited: Set<Int32> = []) {
        self.shell = shell
        state = Mutex((running, exited, [:]))
    }

    /// How many times one process was read, of every pid.
    var reads: Int {
        state.withLock { $0.reads.values.reduce(0, +) }
    }

    /// How many times these pids were read.
    func reads(of pids: Set<Int32>) -> Int {
        state.withLock { state in pids.reduce(0) { $0 + (state.reads[$1] ?? 0) } }
    }

    func readProcessList() -> Result<ProcessList, ReadFailure> {
        Fixture.list([Fixture.facts(shell)] + state.withLock(\.running))
    }

    func scanProcesses(comparedWith _: ProcessBaseline?) -> Result<ProcessScan, ReadFailure> {
        readProcessList().map { ProcessScan(list: $0, baseline: ProcessBaseline(), readWhole: 0, unchanged: 0) }
    }

    func readProcess(_ pid: Int32) -> ProcessReading {
        state.withLock { state in
            state.reads[pid, default: 0] += 1
            let found = ([Fixture.facts(shell)] + state.running).first { $0.key.pid == pid }
            return ProcessReading(pid: pid, facts: found.map { .success($0) } ?? .failure(.gone))
        }
    }

    func readChildren(of process: ProcessKey) -> Result<[Int32], ReadFailure> {
        state.withLock { state in
            guard process == shell else { return .success([]) }
            return .success(state.running.map(\.key.pid) + state.exited.sorted())
        }
    }
}

/// What the fork watch costs when its focus starts children in bulk, as counts that fail if a cost that grows without
/// limit comes back.
struct ForkWatchCostTests {
    static let shell = Fixture.key(10)
    static let focus = Attention(isWatched: true, focus: [shell])

    @Test func `a child that has exited but is not yet reaped is read once, not at every fork, until the next look`() {
        let exited = Set<Int32>(1000 ..< 1500)
        let reader = ReapingShell(shell: Self.shell, exited: exited)
        let watch = ScriptedForkWatch(alive: [Self.shell])
        var driver = CoreDriver()
        driver.core.setProcessAttention(Self.focus, at: .zero)
        driver.look(at: 0, [Fixture.facts(Self.shell)])
        driver.round(at: 0.01, processes: reader, watch: watch)
        // The shell forks again and again; its exited children stay listed until it reaps them.
        for step in 1 ... 40 {
            driver.round(at: 0.01 + Double(step) / 1000, processes: reader, watch: watch, notices: [.forked(Self.shell)])
        }
        #expect(reader.reads(of: exited) == exited.count)
        #expect(driver.core.forkWatch.counts.childrenGone == UInt64(exited.count))
        // The next look has read what the watch left: a fork after it reads each of them once more.
        driver.look(at: 1, [Fixture.facts(Self.shell)])
        driver.round(at: 1.01, processes: reader, watch: watch, notices: [.forked(Self.shell)])
        driver.round(at: 1.02, processes: reader, watch: watch, notices: [.forked(Self.shell)])
        #expect(reader.reads(of: exited) == 2 * exited.count)
    }
}
