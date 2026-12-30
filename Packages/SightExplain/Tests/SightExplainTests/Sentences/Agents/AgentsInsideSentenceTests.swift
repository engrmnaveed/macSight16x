// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import Testing

/// The words for an app with an agent inside, in the Agents list and in Network (M2-41), as the copy guide has them.
struct AgentsInsideSentenceTests {
    /// What the list says under an app that these agents run in.
    static func said(
        _ agents: [Subject],
        in app: Subject,
        _ kind: SentenceReading.Kind = .styled
    ) throws -> SentenceReading {
        let today = try Inside.today([app], agents.enumerated().map { place, agent in
            Inside.session(agent, in: app, began: Double(place))
        })
        let actor = try #require(today.markedApps.first)
        let mark = try #require(today.mark(of: actor))
        return Sentence.agentsInside(mark, of: actor, context: AgentsWords.context).reading(kind)
    }

    @Test func `the list says which agents run in an app, as the guide has it`() throws {
        let app = try Subjects.observed("app-a")
        let (claude, codex) = try (Subjects.registered("Claude Code"), Subjects.registered("Codex"))
        let one = try Self.said([claude], in: app)
        #expect(try one.text == CopyGuide.pattern("An agent in an app"))
        #expect(one.names.map { String(one.text[$0.range]) } == ["Claude Code"])
        #expect(one.names.map(\.slot) == [.actor])
        #expect(try Self.said([claude, codex], in: app).text == CopyGuide.pattern("Several agents in an app"))
    }

    @Test func `of an app with an agent of its own it says that the two can't be told apart`() throws {
        let cursor = try Inside.registered("Cursor")
        let own = try Self.said([], in: cursor)
        #expect(try own.text == CopyGuide.pattern("An app with its own agent"))
        #expect(own.names.map { String(own.text[$0.range]) } == ["Cursor"] && own.names.map(\.slot) == [.tool])
        let both = try Self.said([Subjects.registered("Claude Code")], in: cursor)
        #expect(both.text
            == "Claude Code is running in it. Cursor's own agent can't be told apart from the app.")
        #expect(both.names.map(\.origin) == [.dataFile, .dataFile])
    }

    /// Three are named, and the rest are counted, so that the line stays one a person reads.
    @Test func `of more than three agents it names three and counts the rest`() throws {
        let app = try Subjects.observed("app-a")
        let agents = try (1 ... 5).map { try Agents.observed("agent-\($0)") }
        let words = [3, 4, 5].map { count in try? Self.said(Array(agents.prefix(count)), in: app).text }
        #expect(words == [
            "agent-1, agent-2, and agent-3 are running in it.",
            "agent-1, agent-2, agent-3, and 1 more are running in it.",
            "agent-1, agent-2, agent-3, and 2 more are running in it.",
        ])
    }

    /// An agent that the registry does not list has a name anybody can choose.
    @Test func `an observed name keeps its rules in the sentence`() throws {
        let app = try Subjects.observed("app-a")
        let plain = try Self.said([Agents.observed("Example Agent")], in: app, .plain)
        #expect(plain.text == "\u{201C}Example Agent\u{201D} is running in it.")
        #expect(try Self.said([Agents.observed("macOS")], in: app).text
            == "A program named macOS is running in it.")
        #expect(try Self.said([Agents.observed("\u{202E}\u{200B}")], in: app).text
            == "A program with no readable name is running in it.")
    }

    @Test func `in Network it says that an app's places may be its own agent's, as the guide has it`() throws {
        let words = try Sentence.mayIncludeOwnAgent(of: Inside.registered("Cursor"), context: AgentsWords.context)
        #expect(try words.text == CopyGuide.pattern("Its connections, in Network"))
    }

    @Test func `the rest of the apps are the other apps, counted as the apps are`() throws {
        func title(_ apps: Figure<Int>?) throws -> String {
            let summary = try apps.map {
                try AppsSummary(apps: $0, onlineNow: Agents.notKnown(Int.self), totals: Agents.totals(1, sent: 1))
            }
            return Sentence.otherAppsTitle(summary, context: AgentsWords.context).text
        }
        #expect(try title(Agents.exact(6)) == "Other apps (6)")
        #expect(try title(Agents.atLeast(6)) == "Other apps (at least 6)")
        #expect(try title(nil) == "Other apps" && title(Agents.notKnown(Int.self)) == "Other apps")
    }
}
