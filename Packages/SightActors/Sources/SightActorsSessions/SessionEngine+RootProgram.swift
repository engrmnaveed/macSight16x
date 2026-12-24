// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// The program each session was recognized by (actors-and-agents §4, "The root's program").
///
/// It is taken from the root's record when the session starts, and nothing is read for it: the engine has only what
/// the stream said. Every answer takes the session's own when it is worked out, and holds it from then on, for when the
/// session is no longer kept.
extension SessionEngine {
    /// The program this session was recognized by, if a record of its root process gives it: the recognizer must find
    /// the session's agent in it by the session's rule. A root process that runs something else by now gives nothing,
    /// never that other program.
    func program(of root: SessionRoot, in record: ObservedProcess) -> SessionRootProgram {
        guard let match = recognizer.sessionRoot(record),
              SessionRoot(process: record.key, agent: match.agent, rule: match.rule) == root
        else { return .notKnown }
        return SessionRootProgram(of: record)
    }

    /// The program for an answer that names this session: the session's own while the engine keeps it, else what the
    /// process's answer before this one held, else what the session had when it was dropped, and never worked out again
    /// for a session that was kept: the recognizer may have changed since. A session never kept has only what the table
    /// still has of the root process.
    func rootProgram(of root: SessionRoot, heldBy before: Tracked?) -> SessionRootProgram {
        if let index = sessions.index(forKey: root) {
            return sessions.values[index].rootProgram
        }
        if let before, before.answer.session == root, let program = before.rootProgram, program.isKnown {
            return program
        }
        if let dropped = droppedPrograms[root.process]?.first(where: { $0.session == root }) {
            return dropped.program
        }
        guard let record = table.process(root.process) else { return .notKnown }
        // The record is the latest. If the process left a program that this session could have been recognized by too,
        // or more programs than are kept, nothing says which of them it was.
        let past = table.past(of: root.process)
        let leftOne = past.programs.contains { left in
            var earlier = record
            earlier.executablePath = left.executablePath
            earlier.signing = left.signing
            return program(of: root, in: earlier).isKnown
        }
        return leftOne || !past.hasEveryProgram ? .notKnown : program(of: root, in: record)
    }

    /// Adds the signature of a kept session's program that was not read when the session was found by the program's
    /// path: to the session, and to every answer that names it.
    ///
    /// Only for the very program. The root's own answer goes on naming the session when the process runs another one in
    /// its place, so that says nothing here: the record must give the same path, and the process must not have left
    /// the program since, as far as the table can tell. A signature that is known is never replaced.
    mutating func completeRootProgram(of root: SessionRoot, from record: ObservedProcess) {
        guard let kept = sessions.index(forKey: root), record.signing.isKnown,
              lacksOnlyItsSignature(sessions.values[kept].rootProgram, in: record)
        else { return }
        sessions.values[kept].rootProgram.signing = record.signing
        var index = tracked.startIndex
        while index != tracked.endIndex {
            if tracked.values[index].answer.session == root {
                tracked.values[index].rootProgram?.signing = record.signing
            }
            tracked.formIndex(after: &index)
        }
    }

    /// Whether a session's program has a path and no signature, and its root process, by this record, never ran another
    /// one.
    private func lacksOnlyItsSignature(_ program: SessionRootProgram, in record: ObservedProcess) -> Bool {
        guard !program.signing.isKnown, case let .known(path) = program.path, record.executablePath.isKnown(as: path)
        else { return false }
        let past = table.past(of: record.key)
        return past.hasEveryProgram && !past.programs.contains { $0.executablePath.isKnown(as: path) }
    }

    /// The root of the session an answer names, if the signature of the program that session was recognized by is still
    /// to be read, and so still to be added to the answer.
    func rootToBeRead(for held: Tracked) -> ProcessKey? {
        guard let program = held.rootProgram, !program.signing.isKnown, let root = held.answer.session?.process,
              notes[root]?.isToCome == true, let record = table.process(root),
              lacksOnlyItsSignature(program, in: record)
        else { return nil }
        return root
    }
}

private extension ProcessPast {
    /// Whether the table kept every different program the process left. The past of a process that only had another
    /// parent once is not whole either, but no program is missing from it.
    var hasEveryProgram: Bool {
        isWhole || programs.count < Self.programLimit
    }
}

private extension Observed<ObservedString> {
    /// Whether this is known to be the same text, byte for byte. Swift's `==` takes canonically equivalent text as
    /// equal, which could be two files.
    func isKnown(as other: ObservedString) -> Bool {
        guard case let .known(text) = self else { return false }
        return text.isTruncated == other.isTruncated && text.untrusted.utf8.elementsEqual(other.untrusted.utf8)
    }
}
