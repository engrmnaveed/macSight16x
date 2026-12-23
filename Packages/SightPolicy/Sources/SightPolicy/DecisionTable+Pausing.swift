// SPDX-License-Identifier: Apache-2.0

// The backstop for a compile that refuses (policy-engine §8.3): the last table compiled for a stored policy, with the
// person's current pauses. It reads the table alone, not the policy or a data file, so nothing wrong with those can
// refuse it.

public extension DecisionTable {
    /// This table with the pauses given in place of its own, for the app to send when a policy does not compile or a
    /// stored one is not admitted. Everything else is this table's: its mode and settings, its scopes, rules and
    /// grants, its classes and its sessions. Whoever shows the policy must say that this table's rules apply.
    ///
    /// Call it on the last table compiled for a stored policy, not on the last one sent. A change is admitted,
    /// compiled, stored and then sent, so the last table sent can lack a Stop the person saw saved, and this must never
    /// be looser than what the person was told is in force.
    ///
    /// If the pauses need the room, history and then sessions are left out as in a compile, which is the stricter side,
    /// and the header says so. The room is there: a table compiled from an admitted policy leaves it for them
    /// (`TableBudget`). `generation` is the new table's, higher than this one's and than any table's sent since.
    ///
    /// Refuses pauses past their shares (`tooManyPausedActors`, `pausesTooCostlyForTable`), which no admitted policy
    /// has. A table that was not compiled from an admitted policy can also have no room for them (`tooManyRecords`,
    /// `tooLarge`). The answer to any refusal is `pausingAllAgents(generation:)`, which is never refused.
    func replacingPauses(
        with paused: Policy.Paused,
        generation: UInt64
    ) throws(CompileRefusal) -> DecisionTable {
        try paused.checkShares()
        var builder = TableBuilder(self)
        builder.paused = Set(paused.actors.map(ActorName.init))
        return try builder.table { kept in
            header.with(generation: generation, allAgentsPaused: paused.allAgents, leavingOut: kept)
        }
    }

    /// This table with every confirmed agent and bot paused, and everything else as it is, the actors paused one by one
    /// too. It changes the header alone and needs no room, so it can never be refused. It is the answer to any refusal
    /// of `replacingPauses(with:generation:)`, on the same table. `generation` is the new table's, higher than this
    /// one's and than any table's sent since.
    func pausingAllAgents(generation: UInt64) -> DecisionTable {
        DecisionTable(
            header: header.with(generation: generation, allAgentsPaused: true, leavingOut: nil),
            pool: pool,
            actors: actors,
            services: services,
            classes: classes,
            scopes: scopes,
            nameEntries: nameEntries,
            addressEntries: addressEntries,
            groupEntries: groupEntries,
            rules: rules,
            grants: grants,
            sessions: sessions,
            knownNames: knownNames,
            knownAddresses: knownAddresses,
            usualUpload: usualUpload,
            paused: paused
        )
    }
}

private extension TableHeader {
    /// The header of a table made from this one's. What this one's table had left out stays said, with what `kept` says
    /// was left out now.
    func with(generation: UInt64, allAgentsPaused: Bool, leavingOut kept: ObservedFit.Kept?) -> TableHeader {
        TableHeader(
            generation: generation,
            knowledgeBase: knowledgeBase,
            registry: registry,
            mode: mode,
            settings: settings,
            allAgentsPaused: allAgentsPaused,
            suffixListNotKnown: suffixListNotKnown,
            knownShed: knownShed || kept?.knownShed ?? false,
            usualUploadsShed: usualUploadsShed || kept?.usualUploadsShed ?? false,
            sessionsShed: sessionsShed || kept?.sessionsShed ?? false
        )
    }
}
