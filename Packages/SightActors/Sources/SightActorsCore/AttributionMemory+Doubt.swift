// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The doubt of one remembered process, beside the doubt its session's chain carries.
extension AttributionMemory {
    /// Whether a process remembered in this session may have been in one the memory lost, or a registry file used
    /// before missed, when it joined.
    ///
    /// A process is first remembered in another process's session only when it joined that session with nothing
    /// remembered for it. If it may have been in a session that was missed then, or the process it joined through may
    /// have been, it is in that doubt for as long as it stays in the session, and so is every process that joins
    /// through it. A session the process is root of has a chain of its own, which says it instead.
    func isInDoubt(_ process: ProcessKey, in session: SessionRoot) -> Bool {
        // No entry is marked until the memory may have lost sessions, so until then the lookup is skipped.
        guard session.process != process, mayHaveLostSessions, let slot = slotOf[process] else { return false }
        return slots[slot].joinedInDoubt
    }

    /// The chain of the session remembered for a process, as that process's answer gives it: while the process is in
    /// doubt in the session (`isInDoubt(_:in:)`), the chain says it may be incomplete.
    func chain(of session: SessionRoot, rememberedFor process: ProcessKey) -> SessionChain {
        chain(of: session, inDoubt: isInDoubt(process, in: session))
    }

    /// The same chain, when the process's own doubt is known already.
    func chain(of session: SessionRoot, inDoubt: Bool) -> SessionChain {
        var held = chain(of: session) ?? .notKnown
        if inDoubt {
            held.isComplete = false
        }
        return held
    }
}
