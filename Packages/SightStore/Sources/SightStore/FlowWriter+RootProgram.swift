// SPDX-License-Identifier: Apache-2.0

import GRDB
import SightActorsCore
import SightFlows

/// The program each session was recognized by, as its row has it, and what follows from it for where the session
/// connects (store.md §15.7 and §15.9).
extension FlowWriter {
    /// What a session's row says of its program, and whether the list in use then lets the session keep where it
    /// connects.
    struct StoredRoot {
        /// `nil` where this version cannot read it. Nothing is then written over it, and it vouches for nothing.
        let program: FlowRootProgram?
        let keepsFarEnds: Bool

        init(_ program: FlowRootProgram?, by browsers: BrowserList?) {
            self.program = program
            keepsFarEnds = program.flatMap { browsers?.standing(of: $0).keepsFarEnds } ?? false
        }
    }

    // MARK: - What the row says

    /// Teaches a session's row what another word about the session knows of its program.
    mutating func teach(_ program: FlowRootProgram, session: Int64) throws {
        let root = try roots[session]
            ?? StoredRoot(storedProgram(of: session, program.session), by: memory.browsers)
        roots[session] = root
        guard let stored = root.program else { return }
        let taught = stored.taught(by: program)
        guard taught != stored else { return }
        try connection.cachedStatement(sql: StoreSQL.sessionRootLearn)
            .execute(arguments: (taught.columns + ["id": session]).arguments)
        roots[session] = StoredRoot(taught, by: memory.browsers)
    }

    /// The program on a session's row, or `nil` where this version cannot read it.
    private func storedProgram(of id: Int64, _ session: SessionRoot) throws -> FlowRootProgram? {
        let statement = try connection.cachedStatement(sql: StoreSQL.sessionRootProgram)
        guard let row = try FlowRow.fetchOne(statement, ["id": id]) else { throw FlowRowRefusal.missing }
        return try row.rootProgramIfReadable(of: session)
    }

    // MARK: - Where the session connects

    /// Whether a connection may be stored with where it goes, by the row of the session it is of, or outside any by the
    /// row of its process (`rowHasProgram(of:id:)`). The row is asked and not the connection's own answer: a clearing
    /// finds the session by its row, and an answer that knows less for a session whose row knows is right to keep the
    /// far end.
    ///
    /// Where the row does not cover the program the answer names, it may not, and nobody is at fault. After Sight was
    /// off, the process may run another copy of the agent's program, and the row keeps the first; or the row let go of
    /// its path long after the session ended, and one of its processes still connects. A clearing would not find such a
    /// connection by the row.
    ///
    /// Where the row covers it and does not say that it is no browser's, it may not either. Nobody is at fault where
    /// the answer by itself is no browser's: its provider can never read a signature, and the row has one from a run
    /// whose provider did. Else whoever hands the far end over asked the same list about the same program and is
    /// wrong, and it is refused.
    func rowLetsKeepFarEnd(
        of attribution: FlowAttribution,
        session: Int64?,
        process: Int64?
    ) throws(FlowRefusal) -> Bool {
        guard let program = attribution.rootProgram else {
            guard let told = attribution.process, let process, rowHasProgram(of: told, id: process) else {
                return false
            }
            // On a later run the row can know the signature before the pipeline does.
            if !told.signing.isKnown, let stored = programs[process], stored.signing.isKnown {
                return memory.browsers?.keepsFarEnds(of: stored, storedFor: attribution.actor.key) == true
            }
            return true
        }
        guard let session, let root = roots[session], root.program?.covers(program) == true else { return false }
        guard !root.keepsFarEnds else { return true }
        guard memory.browsers?.standing(of: program).keepsFarEnds == true else { throw .sessionFarEnd }
        return false
    }

    /// A first record as it may be stored: without its far end where its session's or its process's row does not let it
    /// be kept.
    mutating func allowed(_ opening: FlowOpening, session: Int64?, process: Int64?) throws -> FlowOpening {
        guard !opening.facts.isFarEndNotKept,
              try !rowLetsKeepFarEnd(of: opening.attribution, session: session, process: process)
        else { return opening }
        memory.farEndsLeftOut += 1
        let facts = opening.facts.farEndNotKept()
        return try FlowOpening(
            run: opening.run,
            facts: facts,
            attribution: opening.attribution,
            destination: facts.destination
        )
    }
}

extension FlowRootProgram {
    /// What a session's row says of its program after another word about the session: each fact that nobody had given
    /// is taken in, and a known one never changes. The word must know what the row does, and the same: a signature then
    /// never lands beside the path of another copy, nor a path beside another signature. What the store let go of stays
    /// gone, and with it whatever only it could tell.
    func taught(by other: FlowRootProgram) -> FlowRootProgram {
        guard path.unknownCode != .notKept, other.covers(self) else { return self }
        return FlowRootProgram(
            session: session,
            path: path.completed(by: other.path),
            signing: signing.completed(by: other.signing)
        )
    }
}

private extension FlowFact {
    /// This fact, or another word's where this one was only not reported. That a provider cannot know it is more than
    /// that nobody said it, and less than the fact.
    func completed(by other: FlowFact) -> FlowFact {
        switch (self, other) {
        case (.unknown(.notReported), .known), (.unknown(.notCovered), .known),
             (.unknown(.notReported), .unknown(.notCovered)): other
        default: self
        }
    }
}
