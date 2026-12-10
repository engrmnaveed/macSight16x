// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The rules that make one reading of a process from the system's calls (architecture §16.9).
///
/// Pure: it calls only what `Calls` gives it. One reading of a process reads its kernel record with its key (pid and
/// start time, parent's pid, owner, short name), its program's path, its working folder if it is the person's, its
/// parent's key, and last a cheaper record of it again (`recheck`), in that order:
/// - **Gone only when it has exited.** A process is gone when no process holds its pid, when a record says it has
///   exited (a zombie, or one working on exiting: every read of such a process says gone, whichever call disagrees),
///   or when the second record gives another start time. A call other than the records that fails for a process
///   still there leaves only that fact unknown.
/// - **Refused only when its key could not be read.** A process whose first record was refused, or was not
///   supported, is not identified (`refused` or `notSupported`). A process whose key was read is identified, and each
///   other fact it could not read is `notReported` in its facts: a process read in part is never refused as a whole.
/// - **The owner is read with the key**, in the same record, so a process identified always has a known owner.
/// - **The parent's key is read inside the span the child's two records bracket**: the parent's pid from the first
///   record, the parent's key, then the parent's pid from the second record. If both name the same pid, the parent
///   lived throughout and its key is the one read; otherwise, or if the parent had exited or could not be read, the
///   parent is `notReported`. That rests on a process whose parent exits being given to pid 1 at once
///   (actors-and-agents §2, **Verify**; seen in this package's live tests).
/// - **A program replaced during the read** shows as a change of owner or short name between the two records: the
///   path and the working folder are then `notReported` for this look, since either program may be the one read.
///
/// A list reads each listed process's key once: all first records, highest pid first, then for each process its
/// path, folder and second record. A parent usually has a lower pid than its child, so its first record was read
/// after the child's and before the child's second: its key is taken from it. A parent read before its child, or
/// not listed, has its key read again just before the child's second record.
///
/// **A stated limit.** The second record gives a start time only where the system gives the long record: for the
/// person's own processes. It gives none for another account's process, nor for one of the person's whose pid passes
/// to another account's process between its two records. Without it, a change of owner or parent pid between the two
/// records is checked on the full record, which has the start time, so such a reuse reads gone. A pid handed to a new
/// process of the same account with the same parent pid goes unseen: the read gives the old key, alive, and a new
/// short name as if it ran another program (its path and folder not reported); the next list reads the new key, and
/// the old process ends there. In a list the span between a process's two records is most of a scan, not one read,
/// since every first record is read before any second (a review measured a median of 7.7 ms and at most 10.1 ms), and
/// the kernel hands out pids in turn, so the pid would have to come round, some 99,900 new processes, within it
/// (**Verify**).
package struct ProcessRead<Calls: ProcessCalls>: Sendable {
    let calls: Calls

    /// The account the person's processes run as. Only their working folder is read.
    let personUserID: UInt32

    package init(calls: Calls, personUserID: UInt32) {
        self.calls = calls
        self.personUserID = personUserID
    }

    /// Every process the system lists, each read once, or why the list could not be read. A list that does not hold
    /// the process reading it, as an empty one, is not a list of what runs: read as whole, it would end every process,
    /// so it is a failed read (`notSupported`), cut or not.
    package func list() -> Result<ProcessList, ReadFailure> {
        calls.processIDs().flatMap { listed in
            guard listed.pids.contains(calls.readerPID()) else { return .failure(.notSupported) }
            return .success(read(listed))
        }
    }

    /// Reads each listed process once.
    func read(_ listed: PIDList) -> ProcessList {
        let order = Array(Set(listed.pids)).sorted(by: >)
        var firsts: [Int32: (record: Result<KernelProcessRecord, ReadFailure>, turn: Int)] = [:]
        for (turn, pid) in order.enumerated() {
            firsts[pid] = (living(pid), turn)
        }
        var facts: [Int32: Result<ProcessFacts, ReadFailure>] = [:]
        for pid in order {
            guard let first = firsts[pid] else { continue }
            facts[pid] = first.record.flatMap { record in
                self.facts(after: record) {
                    // The parent's first record, if it was read after the child's; otherwise its key again now.
                    if let parent = firsts[record.parentPID], parent.turn > first.turn {
                        return try? parent.record.get().key
                    }
                    return parentKey(of: record)
                }
            }
        }
        return ProcessList(
            processes: listed.pids.map { ProcessReading(pid: $0, facts: facts[$0] ?? .failure(.gone)) },
            isComplete: listed.isComplete
        )
    }

    /// One process, read on its own.
    package func process(_ pid: Int32) -> ProcessReading {
        ProcessReading(pid: pid, facts: facts(of: pid))
    }

    /// The facts of the process on `pid`, or why not even its key could be read.
    func facts(of pid: Int32) -> Result<ProcessFacts, ReadFailure> {
        living(pid).flatMap { first in facts(after: first) { parentKey(of: first) } }
    }

    /// The pids of this very process's children, or why they could not be listed: `gone` when the pid no longer
    /// belongs to it, before or after the list was read.
    package func children(of key: ProcessKey) -> Result<[Int32], ReadFailure> {
        confirm(key).flatMap { calls.childIDs(of: key.pid) }.flatMap { pids in
            confirm(key).map { pids.filter { $0 > 0 } }
        }
    }

    /// The path of the program this very process runs now, decoded exactly as its facts decode it, so the two are the
    /// same text for the same program: `gone` when the pid no longer belongs to it, `notSupported` when the path is
    /// not UTF-8.
    package func executablePath(of key: ProcessKey) -> Result<ObservedString, ReadFailure> {
        confirm(key).flatMap { decodedPath(of: key.pid) }.flatMap { path in
            guard case let .known(text) = path else { return .failure(.notSupported) }
            return .success(text)
        }
    }
}

extension ProcessRead {
    /// The rest of a reading, after the first record: the path, the folder, the parent's key (`parent`, read between
    /// the two records), and the second record.
    func facts(after first: KernelProcessRecord, parent: () -> ProcessKey?) -> Result<ProcessFacts, ReadFailure> {
        let pid = first.key.pid
        let path = decodedPath(of: pid)
        let folder = first.ownerUserID == personUserID ? workingDirectory(of: pid) : .unknown(.notCovered)
        let parentKey = first.parentPID >= 0 && first.parentPID != pid ? parent() : nil
        var second: ProcessRecheck
        switch calls.recheck(of: pid) {
        case let .success(record) where !record.hasExited: second = record
        case .success: return .failure(.gone)
        case let .failure(failure): return .failure(failure)
        }
        // Without a start time, a change of owner or parent may be another process on the pid, not an exec: the full
        // record, which has the start time, tells, and stands as the second record.
        if second.startMicroseconds == nil,
           second.ownerUserID != first.ownerUserID || second.parentPID != first.parentPID
        {
            switch living(pid) {
            case let .success(full):
                second = ProcessRecheck(
                    startMicroseconds: full.key.startMicroseconds,
                    parentPID: full.parentPID,
                    ownerUserID: full.ownerUserID,
                    name: full.name,
                    hasExited: full.hasExited
                )
            case let .failure(failure):
                return .failure(failure)
            }
        }
        if let start = second.startMicroseconds, start != first.key.startMicroseconds {
            return .failure(.gone)
        }
        // Short names compare on the bytes every call gives, whichever calls gave the two records.
        let limit = ObservedText.shortNameLimit
        let replaced = second.ownerUserID != first.ownerUserID || second.name.prefix(limit) != first.name.prefix(limit)
        let parentFact: Observed<ProcessKey> = if let parentKey, second.parentPID == first.parentPID {
            .known(parentKey)
        } else {
            .unknown(.notReported)
        }
        return .success(ProcessFacts(
            key: first.key,
            parent: parentFact,
            ownerUserID: .known(second.ownerUserID),
            executablePath: replaced ? .unknown(.notReported) : (try? path.get()) ?? .unknown(.notReported),
            name: ObservedText.name(Array(second.name.prefix(limit))),
            workingDirectory: replaced ? .unknown(.notReported) : folder
        ))
    }

    /// The kernel's record of the process on `pid`, if it has not exited: `gone` when no process holds the pid or the
    /// one that does has exited; `notSupported` for a record of another pid.
    func living(_ pid: Int32) -> Result<KernelProcessRecord, ReadFailure> {
        calls.record(of: pid).flatMap { record in
            if record.key.pid != pid {
                return .failure(.notSupported)
            }
            return record.hasExited ? .failure(.gone) : .success(record)
        }
    }

    /// Succeeds when the process on the key's pid is this very process and has not exited.
    func confirm(_ key: ProcessKey) -> Result<Void, ReadFailure> {
        living(key.pid).flatMap { record in
            record.key == key ? .success(()) : .failure(.gone)
        }
    }

    /// The program's path as a fact, or why the call failed.
    func decodedPath(of pid: Int32) -> Result<Observed<ObservedString>, ReadFailure> {
        calls.executablePath(of: pid).map(ObservedText.path)
    }

    /// The working folder as a fact: `notReported` when it could not be read.
    func workingDirectory(of pid: Int32) -> Observed<ObservedString> {
        (try? calls.workingDirectory(of: pid).get()).map(ObservedText.path) ?? .unknown(.notReported)
    }

    /// The parent's key from its record, read now: `nil` when the parent's record could not be read or says it has
    /// exited.
    func parentKey(of child: KernelProcessRecord) -> ProcessKey? {
        guard case let .success(parent) = living(child.parentPID) else { return nil }
        return parent.key
    }
}
