// SPDX-License-Identifier: Apache-2.0

/// What the client reads of one process in a message, reduced to numbers, Booleans and a bucket. The client fills it
/// from the system's process description, reading each field only when the message's version carries it. It holds
/// process numbers, so it is not a report record and never reaches a report.
struct ProcessFacts: Sendable, Equatable {
    var key = ProcessKey(pid: 0, version: 0)
    /// The parent's process number now, and when the process was made.
    var parentNumber: Int32 = 0
    var originalParentNumber: Int32 = 0
    /// The parent and the responsible process, from their audit tokens: `nil` when the message's version has none.
    var parent: ProcessKey?
    var responsible: ProcessKey?
    var hasStartTime = false
    var hasTerminal = false
    var hasSigningID = false
    var hasTeam = false
    var isPlatformBinary = false
    var bucket = ProcessBucket.absent
}

/// How often each field of a process was there, for one kind of event. Each count is out of `seen`.
struct PresenceRecord: ReportRecord {
    var kind = EventKind.processStart
    var seen: UInt64 = 0
    var withStartTime: UInt64 = 0
    var withTerminal: UInt64 = 0
    var withSigningIdentity: UInt64 = 0
    var teamSigned: UInt64 = 0
    var platformBinary: UInt64 = 0
    /// The parent and the responsible process were both given.
    var withParentAndResponsible: UInt64 = 0
    /// Both given, and different processes.
    var responsibleNotParent: UInt64 = 0
    /// The parent now is not the parent the process was made by.
    var reparented: UInt64 = 0

    mutating func add(_ facts: ProcessFacts) {
        seen &+= 1
        withStartTime &+= facts.hasStartTime ? 1 : 0
        withTerminal &+= facts.hasTerminal ? 1 : 0
        withSigningIdentity &+= facts.hasSigningID ? 1 : 0
        teamSigned &+= facts.hasTeam ? 1 : 0
        platformBinary &+= facts.isPlatformBinary ? 1 : 0
        if let parent = facts.parent, let responsible = facts.responsible {
            withParentAndResponsible &+= 1
            responsibleNotParent &+= parent == responsible ? 0 : 1
        }
        reparented &+= facts.parentNumber == facts.originalParentNumber ? 0 : 1
    }
}

/// Forks, program starts and ends, matched through the process table.
struct LineageRecord: ReportRecord {
    var tableCapacity: UInt64 = 0
    var tableHeld: UInt64 = 0
    var tableLongestProbe: UInt64 = 0
    /// Processes not kept because the table had no room for them.
    var tableFull: UInt64 = 0
    var forks: UInt64 = 0
    var forkParentKnown: UInt64 = 0
    /// A fork or program start whose process the table already held under the same version.
    var duplicates: UInt64 = 0
    var programStarts: UInt64 = 0
    /// A program start in a process the table held, which keeps its entry under the new version.
    var programStartsMatched: UInt64 = 0
    /// A program start in a process the table did not hold: it began before the client, or its fork was missed.
    var programStartsUntracked: UInt64 = 0
    var ends: UInt64 = 0
    /// An end of a process the table held since its fork: the fork and the end match.
    var endsMatchingFork: UInt64 = 0
    /// An end of a process the table held since a program start.
    var endsMatchingStart: UInt64 = 0
    /// An end of a process the table did not hold.
    var endsUnmatched: UInt64 = 0
    var presence: [PresenceRecord] = []
}

/// Follows processes through their forks, program starts and ends. Each call touches the fixed table and a few
/// counts, allocates nothing and does no I/O, so it can run in the client's handler under its lock.
///
/// An end that never arrives (lost while the client was busy, or before it started) leaves its process in the table
/// for the rest of the run: no message says the process is gone, and its number and version name that one execution
/// (`ESMessageCore.h`), so nothing else frees its slot. The table never grows past its capacity for it. Once it is
/// full, each new process is counted as `tableFull` and not kept, so its fork, program start and end go unmatched; the
/// report's `tableHeld` and `tableFull` show how far a run got, and the per-kind `lost` count of ends says how many
/// were lost.
struct Lineage: Sendable {
    private(set) var table: ProcessTable
    private(set) var counts = LineageRecord()
    private(set) var lab = LabCounts()
    private var startPresence = PresenceRecord(kind: .processStart)
    private var forkPresence = PresenceRecord(kind: .fork)
    private var endPresence = PresenceRecord(kind: .processEnd)

    init(capacity: Int = ProcessTable.standardCapacity) {
        table = ProcessTable(capacity: capacity)
    }

    /// A fork: `parent` made `child`.
    mutating func fork(parent: ProcessKey, child: ProcessFacts) {
        counts.forks &+= 1
        forkPresence.add(child)
        var entry = ProcessTable.Entry(origin: .fork)
        if var parentEntry = table.entry(for: parent) {
            counts.forkParentKnown &+= 1
            if parentEntry.labDepth > 0 {
                entry.labDepth = parentEntry.labDepth == .max ? .max : parentEntry.labDepth + 1
                parentEntry.labChildren = parentEntry.labChildren == .max ? .max : parentEntry.labChildren + 1
                table.replace(parent, with: parentEntry)
                lab.noteFork(parentChildren: parentEntry.labChildren, childDepth: entry.labDepth)
            }
        }
        count(table.insert(child.key, entry))
    }

    /// A program start: the process known as `before` now runs the program described by `after`, under a new version.
    mutating func programStart(before: ProcessKey, after: ProcessFacts) {
        counts.programStarts &+= 1
        startPresence.add(after)
        var entry: ProcessTable.Entry
        if let kept = table.remove(before) {
            counts.programStartsMatched &+= 1
            entry = kept
        } else {
            counts.programStartsUntracked &+= 1
            entry = ProcessTable.Entry(origin: .programStart)
        }
        if after.bucket == .ourLab {
            entry.labDepth = max(entry.labDepth, 1)
            lab.noteLabStart(after)
        } else {
            entry.labDepth = 0
        }
        count(table.insert(after.key, entry))
    }

    /// A process ended.
    mutating func end(_ process: ProcessFacts) {
        counts.ends &+= 1
        endPresence.add(process)
        guard let entry = table.remove(process.key) else {
            counts.endsUnmatched &+= 1
            return
        }
        switch entry.origin {
        case .fork: counts.endsMatchingFork &+= 1
        case .programStart: counts.endsMatchingStart &+= 1
        }
        if entry.labDepth > 0 {
            lab.noteLabEnd(process, fromFork: entry.origin == .fork)
        }
    }

    private mutating func count(_ insertion: ProcessTable.Insertion) {
        switch insertion {
        case .inserted: break
        case .duplicate: counts.duplicates &+= 1
        case .full: counts.tableFull &+= 1
        }
    }

    /// The counts as a report holds them. Allocates; never called in the handler.
    var record: LineageRecord {
        var result = counts
        result.tableCapacity = UInt64(table.capacity)
        result.tableHeld = UInt64(table.held)
        result.tableLongestProbe = UInt64(table.longestProbe)
        result.presence = [startPresence, forkPresence, endPresence]
        return result
    }
}
