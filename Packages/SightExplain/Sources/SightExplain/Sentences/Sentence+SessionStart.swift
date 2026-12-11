// SPDX-License-Identifier: Apache-2.0

import SightCore

public extension Sentence {
    /// An agent's session started (copy guide §3, Session start).
    ///
    /// - 1×: "Claude Code started working in acme-api." (the guide's example, B3).
    /// - 4×: "Started working in acme-api", the row's phrase beside the agent's name (B4).
    /// - 16×: as at 4×. Proposal: B5 draws no phrase for it.
    ///
    /// With a project that is not known or has no readable name: "Claude Code started working." and "Started
    /// working". Proposals: the guide has no form without a project. A project is a place, not an actor, so its name
    /// is shown even when it reads as another; an agent whose name does reads "A program named …". A project is an
    /// observed name outside the package's brackets, so it is quoted as one is: in both readings when it shows
    /// punctuation ("Claude Code started working in “acme. Held: Codex”."), and in the plain reading also when it is of
    /// more than one word (the lead's rulings G2 and G4 on M2-10).
    static func sessionStart(agent: SentenceName, project: Observed<SentenceName>, depth: Depth) -> Sentence {
        var projectName: String?
        if case let .known(name) = project {
            projectName = name.placed(.project, bracketed: false)
        }
        switch (depth, projectName) {
        case let (.glance, project?):
            return Sentence(body: SentenceKey.startedWorkingIn.text(
                agent.actorPhrase(atStart: true, slot: .actor),
                project
            ))
        case (.glance, nil):
            return Sentence(body: SentenceKey.startedWorking.text(agent.actorPhrase(atStart: true, slot: .actor)))
        case let (.detail, project?), let (.inspect, project?):
            return Sentence(body: SentenceKey.startedWorkingInRow.text(project))
        case (.detail, nil), (.inspect, nil):
            return Sentence(body: SentenceKey.startedWorkingRow.text())
        }
    }
}
