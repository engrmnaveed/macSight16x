// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The rules that make one reading of a process from the system's calls (architecture §16.9).
///
/// Pure: it calls only what `Calls` gives it. One reading of a process reads its kernel record (key, parent's pid,
/// owner, short name), its program's path, its working folder if it is the person's, its parent's record, and its own
/// record again, in that order:
/// - **Gone only when it has exited.** A process is gone when no process holds its pid, when its record says it has
///   exited (a zombie, or one working on exiting: every read of such a process says gone, whichever call disagrees),
///   or when the second record names another process. A call other than the record that fails for a process still
///   there leaves only that fact unknown.
/// - **Refused only when its key could not be read.** A process whose record was refused, or was not supported, is
///   not identified (`refused` or `notSupported`). A process whose key was read is identified, and each other fact it
///   could not read is `notReported` in its facts: a process read in part is never refused as a whole.
/// - **The owner is read with the key**, in the same record, so a process identified always has a known owner.
/// - **The parent's key is read in one step**: the parent's pid from the first record, that pid's record, then the
///   parent's pid from the second record. If both name the same pid, the parent lived throughout and its key is the
///   one read; otherwise, or if the parent had exited or could not be read, the parent is `notReported`. That rests on
///   a process whose parent exits being given to pid 1 at once (actors-and-agents §2, **Verify**).
/// - **A program replaced during the read** shows as a change of owner or short name between the two records: the
///   path and the working folder are then `notReported` for this look, since either program may be the one read.
struct ProcessRead<Calls: ProcessCalls>: Sendable {
    let calls: Calls

    /// The account the person's processes run as. Only their working folder is read.
    let personUserID: UInt32

    /// Every process the system lists, each read as `process(_:)` reads it, or why the list could not be read.
    func list() -> Result<ProcessList, ReadFailure> {
        calls.processIDs().map { listed in
            ProcessList(processes: listed.pids.map(process), isComplete: listed.isComplete)
        }
    }

    /// One process, read on its own.
    func process(_ pid: Int32) -> ProcessReading {
        ProcessReading(pid: pid, facts: facts(of: pid))
    }

    /// The facts of the process on `pid`, or why not even its key could be read.
    func facts(of pid: Int32) -> Result<ProcessFacts, ReadFailure> {
        let first: KernelProcessRecord
        switch living(pid) {
        case let .success(record): first = record
        case let .failure(failure): return .failure(failure)
        }
        let path = decodedPath(of: pid)
        let folder = first.ownerUserID == personUserID ? workingDirectory(of: pid) : .unknown(.notCovered)
        let parent = parentKey(of: first)
        let second: KernelProcessRecord
        switch living(pid) {
        case let .success(record): second = record
        case let .failure(failure): return .failure(failure)
        }
        guard second.key == first.key else { return .failure(.gone) }
        let replaced = second.ownerUserID != first.ownerUserID || second.name != first.name
        let parentFact: Observed<ProcessKey> = if let parent, second.parentPID == first.parentPID {
            .known(parent)
        } else {
            .unknown(.notReported)
        }
        return .success(ProcessFacts(
            key: first.key,
            parent: parentFact,
            ownerUserID: .known(second.ownerUserID),
            executablePath: replaced ? .unknown(.notReported) : (try? path.get()) ?? .unknown(.notReported),
            name: ObservedText.name(second.name),
            workingDirectory: replaced ? .unknown(.notReported) : folder
        ))
    }

    /// The pids of this very process's children, or why they could not be listed: `gone` when the pid no longer
    /// belongs to it, before or after the list was read.
    func children(of key: ProcessKey) -> Result<[Int32], ReadFailure> {
        confirm(key).flatMap { calls.childIDs(of: key.pid) }.flatMap { pids in
            confirm(key).map { pids.filter { $0 > 0 } }
        }
    }

    /// The path of the program this very process runs now, decoded exactly as its facts decode it, so the two are the
    /// same text for the same program: `gone` when the pid no longer belongs to it, `notSupported` when the path is
    /// not UTF-8.
    func executablePath(of key: ProcessKey) -> Result<ObservedString, ReadFailure> {
        confirm(key).flatMap { decodedPath(of: key.pid) }.flatMap { path in
            guard case let .known(text) = path else { return .failure(.notSupported) }
            return .success(text)
        }
    }
}

extension ProcessRead {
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

    /// The parent's key from its record, read between the two records of the child: `nil` when the child names
    /// itself or no pid, or the parent's record could not be read or says it has exited.
    func parentKey(of child: KernelProcessRecord) -> ProcessKey? {
        let pid = child.parentPID
        guard pid >= 0, pid != child.key.pid, case let .success(parent) = living(pid) else { return nil }
        return parent.key
    }
}
