// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What the memory's owner asks of it when a program is read after it started others (docs/engineering/
/// actors-and-agents.md §4, "Members").
package extension AttributionMemory {
    /// Remembers a process in the session of a root it was started under when nothing showed yet that the root had one.
    ///
    /// It came into the session through another process, and is in doubt there if that one is. Its own parent links may
    /// no longer lead there. But what lies between it and the program that was read started after that program's
    /// process did, so what a walk up from that process shows (`reach`) says whether the memory may have lost a session
    /// above this one too.
    mutating func remember(
        _ process: ProcessKey,
        startedIn session: SessionRoot,
        through above: ProcessKey,
        reach: Int64?
    ) {
        remember(
            session,
            chain: chain(of: session) ?? .notKnown,
            for: process,
            above: reach,
            inDoubt: isInDoubt(above, in: session)
        )
    }

    /// The chains it keeps of the sessions that one of these processes is or was the root of.
    func chains(rootedAt processes: Set<ProcessKey>) -> [SessionRoot: SessionChain] {
        var found: [SessionRoot: SessionChain] = [:]
        for (session, held) in chainOf where processes.contains(session.process) {
            found[session] = held.chain
        }
        return found
    }

    /// Says for good that the chain it keeps of a session may be incomplete.
    mutating func doubtChain(of session: SessionRoot) {
        guard let index = chainOf.index(forKey: session) else { return }
        chainOf.values[index].chain.isComplete = false
    }
}

package extension LineageResolver {
    /// What a walk up from a process shows of everything above it, for the doubt a change of registry file brings:
    /// the earliest start, or `nil` if the walk could not compare what lies above. It writes nothing.
    func reach(above record: ObservedProcess, in table: some ProcessTable, memory: AttributionMemory) -> Int64? {
        walk(from: record, linkLimit: Self.depthLimit, in: table, memory: memory).reach
    }
}

package extension ProcessTable {
    /// The parent a walk follows up from a process, or `nil` where a walk ends: at `launchd`, or because the parent is
    /// not known or did not start first. The table need not hold the parent.
    func parentFollowed(from record: ObservedProcess) -> ProcessKey? {
        guard case let .parent(parent) = Walk.parentLink(of: record, in: self) else { return nil }
        return parent
    }

    /// The process the system holds responsible for another, if the resolver may ask about it: another one, known, that
    /// started first. The table need not hold it.
    func responsibleFollowed(from record: ObservedProcess) -> ProcessKey? {
        guard case let .known(responsible) = record.responsible, started(responsible, before: record.key) else {
            return nil
        }
        return responsible
    }
}
