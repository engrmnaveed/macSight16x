// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import Testing

/// The Agents list's status line, its groups and its counts: every singular and plural form, the groups in B6's
/// order, and "Working" and "Idle" never said of an agent whose idleness is not covered (the lead's ruling Q23).
struct AgentsStatusTests {
    /// Runs: so many working, idle and running agents, and so many bots.
    static func runs(_ working: Int, _ idle: Int, _ running: Int, _ bots: Int) throws -> [AgentRun] {
        let since = SampleTime.at(9, 40)
        var runs: [AgentRun] = []
        for _ in 0 ..< working {
            try runs.append(Agents.run(Agents.observed("Zed")))
        }
        for _ in 0 ..< idle {
            try runs.append(Agents.run(
                Agents.observed("Zed"),
                activity: .idle(since: since, activeToday: Agents.notKnown(Duration.self)),
                lastActive: .known(since)
            ))
        }
        for _ in 0 ..< running {
            try runs.append(Agents.run(Agents.observed("Zed"), activity: .notCovered))
        }
        for index in 0 ..< bots {
            // A bot is always on, whatever is known of its idleness.
            let activity: AgentRun.Activity = index.isMultiple(of: 2) ? .notCovered : .working
            try runs.append(Agents.run(Agents.observed("OpenClaw", kind: .bot), activity: activity))
        }
        return runs.shuffled()
    }

    static func status(_ working: Int, _ idle: Int, _ running: Int, _ bots: Int) throws -> String? {
        try Sentence.agentsStatus(runs(working, idle, running, bots), context: AgentsWords.context)?.text
    }

    /// Working, idle, running and bots, and the status line they make.
    static let forms: [([Int], String)] = [
        ([1, 0, 0, 0], "1 agent is working."),
        ([2, 0, 0, 0], "2 agents are working."),
        ([0, 1, 0, 0], "1 agent is idle."),
        ([0, 3, 0, 0], "3 agents are idle."),
        ([0, 0, 1, 0], "1 agent is running."),
        ([0, 0, 2, 0], "2 agents are running."),
        ([0, 0, 0, 1], "1 bot is always on."),
        ([0, 0, 0, 2], "2 bots are always on."),
        ([2, 1, 0, 1], "2 agents are working. 1 is idle, and 1 bot is always on."),
        ([1, 2, 0, 3], "1 agent is working. 2 are idle, and 3 bots are always on."),
        ([2, 1, 0, 0], "2 agents are working. 1 is idle."),
        ([2, 0, 0, 1], "2 agents are working. 1 bot is always on."),
        ([0, 1, 0, 2], "1 agent is idle. 2 bots are always on."),
        ([0, 2, 1, 0], "2 agents are idle. 1 is running."),
        ([1, 1, 1, 1], "1 agent is working. 1 is idle, 1 is running, and 1 bot is always on."),
        ([2, 2, 2, 2], "2 agents are working. 2 are idle, 2 are running, and 2 bots are always on."),
        ([0, 0, 3, 1], "3 agents are running. 1 bot is always on."),
        ([2, 0, 2, 0], "2 agents are working. 2 are running."),
    ]

    @Test(arguments: forms)
    func `every form, singular and plural`(_ counts: [Int], _ expected: String) throws {
        #expect(try Self.status(counts[0], counts[1], counts[2], counts[3]) == expected)
    }

    @Test func `nothing to say with no agent or bot`() throws {
        #expect(try Self.status(0, 0, 0, 0) == nil)
    }

    @Test func `agents whose idleness is not covered are never said to be working or idle`() throws {
        for count in 1 ... 3 {
            let text = try #require(try Self.status(0, 0, count, 0))
            #expect(!text.contains("working") && !text.contains("idle"))
            let runs = try Self.runs(0, 0, count, 0)
            #expect(runs.allSatisfy { AgentGroup($0) == .running })
        }
    }

    @Test func `the counts come from the formatter`() throws {
        let runs = try Array(repeating: Agents.run(Agents.observed("Zed")), count: 1450)
        #expect(Sentence.agentsStatus(runs, context: AgentsWords.context)?.text == "1,450 agents are working.")
    }

    @Test func `each run is in the group of what is known of it`() throws {
        let runs = try Self.runs(1, 1, 1, 2)
        let groups = runs.map(AgentGroup.init)
        #expect(groups.count(where: { $0 == .working }) == 1)
        #expect(groups.count(where: { $0 == .idle }) == 1)
        #expect(groups.count(where: { $0 == .running }) == 1)
        #expect(groups.count(where: { $0 == .bots }) == 2)
        #expect(AgentGroup.allCases == [.working, .idle, .running, .bots])
        #expect(AgentGroup.allCases.map(\.title.text) == ["Working", "Idle", "Running", "Bots"])
    }

    @Test func `a group's rows shown, and the rows a filter matched, of all of them`() {
        let context = AgentsWords.context
        #expect(Sentence.agentsShown(6, of: 9, context: context)?.text == "6 of 9")
        #expect(Sentence.agentsShown(0, of: 1450, context: context)?.text == "0 of 1,450")
        #expect(Sentence.agentsShown(10, of: 9, context: context) == nil)
        #expect(Sentence.agentsShown(-1, of: 9, context: context) == nil)
        #expect(Sentence.agentsMatched(28, of: 46, context: context)?.text == "28 of 46 agents and bots")
        #expect(Sentence.agentsMatched(1, of: 1, context: context)?.text == "1 of 1 agent or bot")
        #expect(Sentence.agentsMatched(0, of: 1, context: context)?.text == "0 of 1 agent or bot")
        #expect(Sentence.agentsMatched(0, of: 2, context: context)?.text == "0 of 2 agents and bots")
        #expect(Sentence.agentsMatched(3, of: 2, context: context) == nil)
        #expect(Sentence.agentsMatched(1, of: -1, context: context) == nil)
    }

    @Test func `the status line and the counts read the same in both readings, with no names`() throws {
        let sentences = try [
            Sentence.agentsStatus(Self.runs(2, 1, 1, 1), context: AgentsWords.context),
            Sentence.agentsShown(6, of: 9, context: AgentsWords.context),
            Sentence.agentsMatched(28, of: 46, context: AgentsWords.context),
        ].compactMap(\.self)
        #expect(sentences.count == 3)
        for sentence in sentences {
            #expect(sentence.reading(.plain).text == sentence.reading(.styled).text)
            #expect(sentence.reading(.plain).names.isEmpty)
        }
    }
}
