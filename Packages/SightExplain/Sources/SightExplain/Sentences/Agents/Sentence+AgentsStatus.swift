// SPDX-License-Identifier: Apache-2.0

public extension Sentence {
    /// The Agents list's status line (B6): how many agents are working, idle or running, and how many bots are always
    /// on, in that order. "2 agents are working. 1 is idle, and 1 bot is always on." (B6), "1 agent is working." (F3),
    /// and every singular and plural form; `nil` with no agent or bot.
    ///
    /// The first group with any run is a sentence of its own, naming agents or bots; the rest follow as clauses, as B6
    /// has them. Each run counts in its group (`AgentGroup`), so "working" and "idle" are said only of agents whose
    /// idleness is covered, and "2 agents are running." of those whose idleness is not (the lead's ruling Q23 on
    /// M2-12). A possible agent is not an agent and is never counted. Counts come only from the formatter.
    static func agentsStatus(_ runs: [AgentRun], context: SentenceContext) -> Sentence? {
        var counts: [AgentGroup: Int] = [:]
        for run in runs {
            counts[AgentGroup(run), default: 0] += 1
        }
        let groups = AgentGroup.allCases.compactMap { group in counts[group].map { (group, $0) } }
        guard let (group, count) = groups.first else { return nil }
        let number = context.formatter.count(count)
        let first = switch group {
        case .working: Plural.key(for: count, one: StatusKey.agentIsWorking, other: .agentsAreWorking).text(number)
        case .idle: Plural.key(for: count, one: AgentStatusKey.agentIsIdle, other: .agentsAreIdle).text(number)
        case .running: Plural.key(for: count, one: AgentStatusKey.agentIsRunning, other: .agentsAreRunning).text(number)
        case .bots:
            AgentStatusKey.oneClause.text(
                Plural.key(for: count, one: AgentStatusKey.botIsAlwaysOn, other: .botsAreAlwaysOn).text(number)
            )
        }
        let clauses = groups.dropFirst().compactMap { clause($0.0, $0.1, context) }
        let rest: String? = switch clauses.count {
        case 1: AgentStatusKey.oneClause.text(clauses[0])
        case 2: AgentStatusKey.twoClauses.text(clauses[0], clauses[1])
        case 3: AgentStatusKey.threeClauses.text(clauses[0], clauses[1], clauses[2])
        default: nil
        }
        return Sentence(body: rest.map { StatusKey.twoSentences.text(first, $0) } ?? first)
    }

    /// A group's rows shown, of all of them: "6 of 9" (F3). `nil` for a count below zero or more shown than there are.
    static func agentsShown(_ shown: Int, of total: Int, context: SentenceContext) -> Sentence? {
        guard shown >= 0, shown <= total else { return nil }
        let formatter = context.formatter
        return Sentence(body: AgentStatusKey.shownOf.text(formatter.count(shown), formatter.count(total)))
    }

    /// The rows a filter matched, of all the agents and bots: "28 of 46 agents and bots" (F3), "1 of 1 agent or bot".
    /// `nil` for a count below zero or more matched than there are.
    static func agentsMatched(_ matched: Int, of total: Int, context: SentenceContext) -> Sentence? {
        guard matched >= 0, matched <= total else { return nil }
        let formatter = context.formatter
        let key = Plural.key(for: total, one: AgentStatusKey.matchedOfOne, other: .matchedOf)
        return Sentence(body: key.text(formatter.count(matched), formatter.count(total)))
    }

    /// A group after the first, as a clause of the status line: "1 is idle", "2 are running", "1 bot is always on".
    /// `nil` for working, which is the first group whenever it is there (`AgentGroup.allCases`), so never a clause.
    private static func clause(_ group: AgentGroup, _ count: Int, _ context: SentenceContext) -> String? {
        let number = context.formatter.count(count)
        return switch group {
        case .working: nil
        case .idle: Plural.key(for: count, one: AgentStatusKey.oneIsIdle, other: .someAreIdle).text(number)
        case .running: Plural.key(for: count, one: AgentStatusKey.oneIsRunning, other: .someAreRunning).text(number)
        case .bots: Plural.key(for: count, one: AgentStatusKey.botIsAlwaysOn, other: .botsAreAlwaysOn).text(number)
        }
    }
}
