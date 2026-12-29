// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore
import SightSampling
@testable import SightSamplingLive
import Synchronization

/// The processes a live test may look at: the test process and the processes it started itself, and, with
/// `descendantsToo`, the processes those started in turn.
final class OwnTree: Sendable {
    private let started = Mutex<Set<Int32>>([])

    /// Whether the descendants of the processes the test started are listed too.
    let descendantsToo: Bool

    init(descendantsToo: Bool = false) {
        self.descendantsToo = descendantsToo
    }

    /// Adds a process the test started.
    func add(_ pid: Int32) {
        started.withLock { _ = $0.insert(pid) }
    }

    /// The test process and the processes it started, highest pid first.
    var pids: [Int32] {
        ([getpid()] + started.withLock { Array($0) }).sorted(by: >)
    }
}

/// The live process calls, with a list of the test's own processes only: the system's list is never read, so the
/// provider reads the record of no other program but the test process's parent chain, which the reading rules read
/// for a parent's key. With `asAnotherAccount`, each process is read along the path another account's process takes
/// (the kernel's record through `sysctl`, and the short record), for measuring what that path costs.
struct OwnTreeCalls: ProcessCalls {
    let tree: OwnTree
    let asAnotherAccount: Bool
    let live = LiveProcessCalls()

    func readerPID() -> Int32 {
        getpid()
    }

    func processIDs() -> Result<PIDList, ReadFailure> {
        guard tree.descendantsToo else { return .success(PIDList(pids: tree.pids, isComplete: true)) }
        // The descendants of the processes the test started, and only theirs: never the system's list.
        var pids = Set(tree.pids)
        var queue = tree.pids.filter { $0 != getpid() }
        while let pid = queue.popLast(), pids.count < 4096 {
            for child in (try? live.childIDs(of: pid).get()) ?? [] where pids.insert(child).inserted {
                queue.append(child)
            }
        }
        return .success(PIDList(pids: pids.sorted(by: >), isComplete: true))
    }

    func record(of pid: Int32) -> Result<KernelProcessRecord, ReadFailure> {
        asAnotherAccount ? live.kernelRecord(of: pid) : live.record(of: pid)
    }

    func recheck(of pid: Int32) -> Result<ProcessRecheck, ReadFailure> {
        asAnotherAccount ? live.shortRecord(of: pid) : live.recheck(of: pid)
    }

    func shortRecord(of pid: Int32) -> Result<ProcessRecheck, ReadFailure> {
        live.shortRecord(of: pid)
    }

    func executablePath(of pid: Int32) -> Result<[UInt8], ReadFailure> {
        live.executablePath(of: pid)
    }

    func programIdentifier(of pid: Int32) -> Result<UUID, ReadFailure> {
        live.programIdentifier(of: pid)
    }

    func workingDirectory(of pid: Int32) -> Result<[UInt8], ReadFailure> {
        live.workingDirectory(of: pid)
    }

    func childIDs(of pid: Int32) -> Result<[Int32], ReadFailure> {
        live.childIDs(of: pid)
    }
}

/// A process reader over the test's own processes, with the live reading rules.
struct OwnTreeReader: ProcessReader {
    let read: ProcessRead<OwnTreeCalls>

    init(_ tree: OwnTree, asAnotherAccount: Bool = false) {
        read = ProcessRead(
            calls: OwnTreeCalls(tree: tree, asAnotherAccount: asAnotherAccount),
            personUserID: asAnotherAccount ? UInt32.max - 1 : LiveProcessReader.currentUserID
        )
    }

    func readProcessList() -> Result<ProcessList, ReadFailure> {
        read.list()
    }

    func scanProcesses(comparedWith baseline: ProcessBaseline?) -> Result<ProcessScan, ReadFailure> {
        read.scan(comparedWith: baseline)
    }

    func readProcess(_ pid: Int32) -> ProcessReading {
        read.process(pid)
    }

    func readChildren(of process: ProcessKey) -> Result<[Int32], ReadFailure> {
        read.children(of: process)
    }
}
