// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// What one look read of one process: its key, and each fact or why that fact could not be read.
///
/// Plain values only. The text is untrusted (`ObservedString`). Arguments and environment values are never part of
/// it: nothing behind this seam reads them.
public struct ProcessFacts: Sendable, Hashable {
    /// The pid and the start time the system reports, read so that a pid that went to another process in between is
    /// not mistaken for this one.
    public var key: ProcessKey

    /// The parent's key, read in one step with the child's (the parent's pid, its start time, then the child's
    /// parent pid again), or why it could not be.
    public var parent: Observed<ProcessKey>

    /// The account the process runs as.
    public var ownerUserID: Observed<UInt32>

    /// The path of its program. Untrusted.
    public var executablePath: Observed<ObservedString>

    /// The identifier its program was built with, read just before the path, for the person's own processes: another
    /// one means another program. It is known beside a path that is not when the system gave no path at all, as for a
    /// program whose file is gone, and not when the path that was read says nothing of the program that runs now. Zero
    /// for a program built without one. Whoever builds a program chooses it: it is compared, and proves nothing.
    public var programIdentifier: Observed<UUID>

    /// Its short name, as the system lists it. Untrusted.
    public var name: Observed<ObservedString>

    /// The folder it works in. Read only for the person's own processes. Untrusted.
    public var workingDirectory: Observed<ObservedString>

    /// Makes the facts of one process from what was read and what was not.
    public init(
        key: ProcessKey,
        parent: Observed<ProcessKey>,
        ownerUserID: Observed<UInt32>,
        executablePath: Observed<ObservedString>,
        programIdentifier: Observed<UUID> = .unknown(.notReported),
        name: Observed<ObservedString>,
        workingDirectory: Observed<ObservedString>
    ) {
        self.key = key
        self.parent = parent
        self.ownerUserID = ownerUserID
        self.executablePath = executablePath
        self.programIdentifier = programIdentifier
        self.name = name
        self.workingDirectory = workingDirectory
    }

    /// These facts, with the path `earlier` gives where the system gave none now and nothing read says that the
    /// process runs another program: the same process, the same short name and the same identifier, each known both
    /// times.
    ///
    /// The system gives no path for a program whose file is gone, and a program can remove its own. The path kept is
    /// the one the program was last read to run from, and says nothing of what lies there now. A process keeps its key
    /// when it runs another program, so the key alone never keeps a path, nor does the short name, which another
    /// program can share.
    func keepingPath(of earlier: ProcessFacts) -> ProcessFacts {
        guard !executablePath.isKnown, earlier.executablePath.isKnown, key == earlier.key,
              name.isKnown, name == earlier.name,
              programIdentifier.isKnown, programIdentifier == earlier.programIdentifier
        else { return self }
        var kept = self
        kept.executablePath = earlier.executablePath
        return kept
    }
}

/// One pid the system listed, and what could be read of the process on it.
public struct ProcessReading: Sendable, Hashable {
    /// The pid as the list gave it.
    public var pid: Int32

    /// The process's facts, or why not even its key could be read: `gone` when it exited after it was listed.
    public var facts: Result<ProcessFacts, ReadFailure>

    /// Makes a reading of one listed pid.
    public init(pid: Int32, facts: Result<ProcessFacts, ReadFailure>) {
        self.pid = pid
        self.facts = facts
    }
}

/// Every process the system listed at one look.
public struct ProcessList: Sendable, Hashable {
    /// The processes, in the order the system listed them.
    public var processes: [ProcessReading]

    /// Whether the list holds every process the system had. False when the reader stopped at its cap: a process
    /// missing from such a list is not taken to have exited.
    public var isComplete: Bool

    /// Makes a list from the readings, and whether it holds every process.
    public init(processes: [ProcessReading], isComplete: Bool) {
        self.processes = processes
        self.isComplete = isComplete
    }
}
