// SPDX-License-Identifier: Apache-2.0

import Darwin
import SightCore
import SightSampling
import SightSamplingLive
import Synchronization

/// The processes the lab may look at: itself, those it started, and all that descend from them. The sampler reads each
/// of them as it does in the app (`LiveProcessReader`), but the list it reads them from is made here, by asking each
/// process for its children. The system's own list is never asked for, so nothing else that runs on this Mac is read,
/// but for two records that name a parent's key, of which only the key is kept: that of the lab's own parent, and that
/// of `launchd`, once it has taken a process whose parent ended.
///
/// A process that lost its parent is no longer any other's child. So every process found once is asked about until it
/// is gone. One whose parent ended before anybody asked for its children is not found, where the system's list has it.
final class LabProcesses: ProcessReader {
    private let live: any ProcessReader
    private let known = Mutex<Set<ProcessKey>>([])

    /// Knows of the lab's own process alone.
    init(
        live: any ProcessReader = LiveProcessReader(personUserID: LiveProcessReader.currentUserID),
        root: Int32 = getpid()
    ) {
        self.live = live
        add(root)
    }

    /// The key of a process of the lab's that runs, which is listed from now on; `nil` when it cannot be read.
    @discardableResult
    func add(_ pid: Int32) -> ProcessKey? {
        guard let key = try? live.readProcess(pid).facts.get().key else { return nil }
        known.withLock { _ = $0.insert(key) }
        return key
    }

    func readProcessList() -> Result<ProcessList, ReadFailure> {
        var found: [ProcessKey: ProcessReading] = [:]
        var queue = Array(known.withLock(\.self))
        // A missed child may already have lost its parent, so no later list of children will find it again.
        var visited: Set<ProcessKey> = []
        while let key = queue.popLast() {
            guard visited.insert(key).inserted else { continue }
            let reading = live.readProcess(key.pid)
            switch reading.facts {
            case let .success(facts) where facts.key == key: break
            case .success, .failure(.gone): continue
            case .failure:
                // A complete list must distinguish a refused reading from a process that is gone.
                found[key] = reading
                continue
            }
            found[key] = reading
            for child in (try? live.readChildren(of: key).get()) ?? [] {
                if let facts = try? live.readProcess(child).facts.get(), isOwn(facts, child: key) {
                    queue.append(facts.key)
                }
            }
        }
        // Keep any keys added by the fork watch during this look.
        known.withLock {
            $0.subtract(visited)
            $0.formUnion(found.keys)
        }
        return .success(ProcessList(
            processes: found.values.sorted { $0.pid > $1.pid },
            isComplete: true
        ))
    }

    /// Every process is read whole at each look: what a comparison keeps from the look before is the live reader's own.
    func scanProcesses(comparedWith _: ProcessBaseline?) -> Result<ProcessScan, ReadFailure> {
        readProcessList().map { list in
            ProcessScan(list: list, baseline: ProcessBaseline(), readWhole: list.processes.count, unchanged: 0)
        }
    }

    /// A child that the fork watch found is one of the lab's from then on, if its parent is: the number that was found
    /// may have gone to another process since.
    func readProcess(_ pid: Int32) -> ProcessReading {
        let reading = live.readProcess(pid)
        if case let .success(facts) = reading.facts, case let .known(parent) = facts.parent {
            known.withLock { known in
                if known.contains(parent) {
                    known.insert(facts.key)
                }
            }
        }
        return reading
    }

    func readChildren(of process: ProcessKey) -> Result<[Int32], ReadFailure> {
        live.readChildren(of: process)
    }

    /// Whether what was read of a child is still that child. Its parent may have ended just now, and `launchd` have
    /// taken it; any other parent says that the number went to another process.
    private func isOwn(_ facts: ProcessFacts, child parent: ProcessKey) -> Bool {
        guard case let .known(now) = facts.parent else { return false }
        return now == parent || now.pid == 1
    }
}
