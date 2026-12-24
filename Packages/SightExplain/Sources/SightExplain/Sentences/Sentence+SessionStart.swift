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
        sessionStart(
            agentPhrase: agent.actorPhrase(atStart: true, slot: .actor),
            project: project,
            verb: .talking,
            depth: depth
        )
    }

    /// A session start from its input (`SessionStart`), in the words of `sessionStart(agent:project:depth:)`, with its
    /// names made now with `context`, by the verb its day takes (`TimelineCoverage.verb`). On a day no source of which
    /// counts what a connection carries, no line says that anything was at work: "Claude Code started in acme-api."
    /// and "Claude Code started.", and at 4× "Started in acme-api" and "Started". Proposals.
    ///
    /// The session's root is the agent itself, so its start names the agent whether or not the root still runs: what
    /// a program left over from a session does is another sentence's (`Subject.actorPhrase`).
    static func sessionStart(
        _ start: SessionStart,
        verb: ConnectionVerb,
        depth: Depth,
        context: SentenceContext
    ) -> Sentence {
        let project: Observed<SentenceName> = start.project.map { text in
            SentenceName(observed: text, reserved: context.reserved)
        }
        return sessionStart(
            agentPhrase: start.subject.agentPhrase(atStart: true, context: context),
            project: project,
            verb: verb,
            depth: depth
        )
    }

    /// The one function that words a session start, from its agent as the sentence names it.
    private static func sessionStart(
        agentPhrase: String,
        project: Observed<SentenceName>,
        verb: ConnectionVerb,
        depth: Depth
    ) -> Sentence {
        var projectName: String?
        if case let .known(name) = project {
            projectName = name.placed(.project, bracketed: false)
        }
        let isGuides = verb == .talking
        let body = switch (depth, projectName) {
        case let (.glance, project?):
            (isGuides ? SessionStartKey.startedWorkingIn : .startedIn).text(agentPhrase, project)
        case (.glance, nil):
            (isGuides ? SessionStartKey.startedWorking : .started).text(agentPhrase)
        case let (.detail, project?), let (.inspect, project?):
            (isGuides ? SessionStartKey.startedWorkingInRow : .startedInRow).text(project)
        case (.detail, nil), (.inspect, nil):
            (isGuides ? SessionStartKey.startedWorkingRow : .startedRow).text()
        }
        return Sentence(body: body)
    }
}

extension Subject {
    /// The agent of a session where a sentence names the session itself (its start, its summary): the agent's own name,
    /// marked, quoted or worded as `SentenceName.actorPhrase(atStart:slot:)` puts it, whether or not the session's root
    /// still runs. A subject with no name, which no subject with a session is, reads as `actorPhrase` reads it.
    func agentPhrase(atStart: Bool, context: SentenceContext) -> String {
        guard let named = sentenceName(context: context) else {
            return actorPhrase(atStart: atStart, tool: nil, context: context)
        }
        return named.actorPhrase(atStart: atStart, slot: .actor)
    }
}
