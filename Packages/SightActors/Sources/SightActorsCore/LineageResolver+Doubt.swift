// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Whether an answer of no session may have missed one because a registry file used before did not know its agent
/// (docs/engineering/actors-and-agents.md §2, "An answer of no session has a rule of its own").
///
/// A walk that reaches `launchd` asks the file in use about the program each process on it runs now. What it does not
/// ask about is a program one of them ran before and replaced: under the file in use that program would have started a
/// session, which the process, and all below it, would still be in. So those programs are what is asked about here.
extension LineageResolver {
    /// Whether an answer of no session kept for a process may have missed one, now that this resolver's recognizer
    /// reads another registry file than the one the answer was given under.
    ///
    /// For an owner that does not resolve the process again, as one that has exited is not, so that no session is
    /// claimed that nobody saw. It reads the memory and writes nothing to it. Besides what counts for an answer given
    /// now, a program on the walks that the recognizer knows as an agent counts too.
    package func mayHaveMissedSession(
        of key: ProcessKey,
        in table: some ProcessTable,
        memory: AttributionMemory
    ) -> Bool {
        guard let record = table.record(key) else { return true }
        let walk = walk(from: record, linkLimit: Self.depthLimit, in: table, memory: memory)
        if walk.meetsAgent || mayHaveMissedSession(on: walk, in: table, memory: memory) {
            return true
        }
        guard let responsible = responsibleProcess(of: record, after: walk, in: table) else {
            return Self.couldNotAskResponsible(of: record, memory: memory)
        }
        let hop = self.walk(from: responsible.record, linkLimit: responsible.linkLimit, in: table, memory: memory)
        return hop.meetsAgent || mayHaveMissedSession(on: hop, in: table, memory: memory)
    }

    /// Whether a registry file used before may have missed a session on a walk that found none: the walk stopped before
    /// `launchd`, so what lies above it was not asked about; or a process on it that may have been read under that file
    /// left a program that the recognizer knows as an agent, or something the table did not keep. Never before the
    /// first change of file.
    func mayHaveMissedSession(on walk: Walk, in table: some ProcessTable, memory: AttributionMemory) -> Bool {
        guard let changedAfter = memory.latestStartBeforeChange else { return false }
        guard walk.end == .launchd else { return true }
        var index = 0
        while index < walk.count {
            let key = walk.keys[index]
            // One that started later was read under the file in use alone.
            if key.startMicroseconds <= changedAfter, mayHaveRunAgent(key, in: table) {
                return true
            }
            index += 1
        }
        return false
    }

    /// Whether a process may have run what the recognizer knows as an agent before the program it runs now.
    private func mayHaveRunAgent(_ key: ProcessKey, in table: some ProcessTable) -> Bool {
        let past = table.past(of: key)
        guard past.isWhole else { return true }
        guard !past.programs.isEmpty, let record = table.record(key) else { return false }
        return past.programs.contains { acceptedMatch(for: $0.record(in: record)) != nil }
    }

    /// Whether the process the system holds responsible for this one could not be asked about, though this one may have
    /// been read under a file used before: the table let it go, it reads as no older than this one, or the walk left no
    /// link for it. A session found through it is not remembered, so nothing else shows that there may have been one.
    static func couldNotAskResponsible(of record: ObservedProcess, memory: AttributionMemory) -> Bool {
        guard let changedAfter = memory.latestStartBeforeChange, record.key.startMicroseconds <= changedAfter,
              case let .known(responsible) = record.responsible
        else { return false }
        // `launchd` runs no agent, and a process responsible for itself was asked about already.
        return responsible.pid > 1 && responsible != record.key
    }
}

private extension Walk {
    /// Whether a process on the walk runs an agent.
    var meetsAgent: Bool {
        var index = 0
        while index < count {
            if matches[index] != nil {
                return true
            }
            index += 1
        }
        return false
    }
}
