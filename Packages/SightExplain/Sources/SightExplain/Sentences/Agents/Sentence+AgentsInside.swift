// SPDX-License-Identifier: Apache-2.0

import SightCore

public extension Sentence {
    /// What the Agents list says under an app with an agent inside: "Claude Code is running in it.", or "Claude Code
    /// and Codex are running in it."; of one with an agent of its own "Cursor's own agent can't be told apart from the
    /// app."; and both, one after the other, where both are so. Of more than three agents the first three are named,
    /// "Claude Code, Codex, OpenClaw, and 2 more are running in it."
    ///
    /// Each name keeps the rules of every other: an agent's as its own row has it, and the app's as in its row.
    static func agentsInside(
        _ mark: AgentsInside.Mark,
        of app: ActorToday,
        context: SentenceContext
    ) -> Sentence {
        let said = [
            agentsRunning(mark.running, context),
            mark.hasOwn ? AgentInsideKey.ownNotToldApart.text(appName(app.subject, atStart: true, context)) : nil,
        ].compactMap(\.self)
        return Sentence(body: said.dropFirst().reduce(said.first ?? "") { StatusKey.twoSentences.text($0, $1) })
    }

    /// The title of the row for the apps without the mark, where apps with it stand above them: "Other apps (6)",
    /// counted as `appsTitle(_:context:)` counts, or "Other apps" where how many there are is not known.
    static func otherAppsTitle(_ apps: AppsSummary?, context: SentenceContext) -> Sentence {
        guard let count = apps?.apps.said else { return Sentence(body: AgentInsideKey.otherApps.text()) }
        let number = part(context.formatter.count(count.number), isWhole: count.isWhole, leading: false)
        return Sentence(body: AgentInsideKey.otherAppsCount.text(number))
    }
}

extension Sentence {
    /// What Network says under the addresses of an app with an agent of its own: "This may include what Cursor's own
    /// agent connected to." Which of them the agent reached is not known, so nothing says more.
    static func mayIncludeOwnAgent(of app: Subject, context: SentenceContext) -> Sentence {
        Sentence(body: AgentInsideKey.mayIncludeOwn.text(appName(app, atStart: false, context)))
    }

    private static func appName(_ app: Subject, atStart: Bool, _ context: SentenceContext) -> String {
        app.actorPhrase(atStart: atStart, tool: nil, context: context, slot: .tool)
    }

    /// "Claude Code is running in it.", or `nil` for no agent.
    private static func agentsRunning(_ agents: [Subject], _ context: SentenceContext) -> String? {
        let named = agents.prefix(3).enumerated().map { place, agent in
            agent.agentPhrase(atStart: place == 0, context: context)
        }
        guard agents.count > named.count else {
            return JoinPhrase.list(named).map {
                Plural.key(for: agents.count, one: AgentInsideKey.isRunning, other: .areRunning).text($0)
            }
        }
        let more = context.formatter.count(agents.count - named.count)
        return AgentInsideKey.areRunning.text(JoinPhrase.threeNamesAndMore.text(named[0], named[1], named[2], more))
    }
}
