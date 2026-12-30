// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import Testing

/// The Agents list's words against the frames that draw them, character for character: B6 at 10:02, C5's sheet and
/// F3's states. Each expected string is also checked against the frame it comes from, so neither can drift unnoticed,
/// and each departure from a frame is a test of its own that names its ruling. Every sentence is checked in both
/// readings: the sample day's names are registry entries or names of one word, so the two read the same.
struct AgentsGoldenTests {
    static let now = SampleTime.now

    /// B6, C5 and F3.
    static let listFrame = "B6-Agents.dc.html"
    static let sheetFrame = "C5-Classify-agent.dc.html"
    static let statesFrame = "F3-Agents-states.dc.html"

    // MARK: B6 at 10:02

    static func claudeCode() throws -> AgentRun {
        try Agents.run(Subjects.registered("Claude Code"))
    }

    /// B6's row for Cursor, an agent there. No day has it since the owner's decision of 30 December 2026 (M2-41): the
    /// sample day has Claude Code's session in storefront-web in its place (the departure below), and Cursor is an app.
    /// It is named by the bundled registry's entry: a subject is named so whenever its attribution matched that entry
    /// (the lead's ruling F4 on the review, amending Q3).
    static func cursor() throws -> AgentRun {
        try Agents.run(
            Subjects.registered("Cursor"),
            project: .named(ObservedString("storefront-web"), parent: nil),
            start: .began(SampleTime.at(8, 47))
        )
    }

    /// The lead's ruling F4 on the review: an observed name that merely equals a registry entry's name stays marked,
    /// and the marking is never relaxed. The bundled registry lists Cursor, so a program that only calls itself Cursor
    /// reads "A program named Cursor"; with no registry read, nothing marks it.
    @Test func `an observed name equal to a registry entry's stays marked (ruling F4)`() throws {
        let observed = try Agents.run(Agents.observed("Cursor"))
        #expect(Sentence.agentName(observed, context: AgentsWords.context).text == "A program named Cursor")
        let withoutRegistry = SentenceContext(
            reserved: .withoutRegistry,
            suffixes: Suffixes.bundled,
            formatter: Formats.formatter
        )
        #expect(Sentence.agentName(observed, context: withoutRegistry).text == "Cursor")
    }

    static func codex() throws -> AgentRun {
        try Agents.run(
            Subjects.registered("Codex"),
            project: .named(ObservedString("infra-scripts"), parent: nil),
            start: .began(SampleTime.at(8, 5)),
            activity: .idle(since: SampleTime.at(9, 40), activeToday: Agents.exact(.seconds(95 * 60))),
            lastActive: .known(SampleTime.at(9, 40))
        )
    }

    /// OpenClaw, idle since its 03:10 check, which the sample day's connections at 03:10 make its last activity: "Last
    /// active" is said only when idleness is covered (the lead's ruling F1 on the review).
    static func openClaw() throws -> AgentRun {
        try Agents.run(
            Agents.observed("OpenClaw", kind: .bot),
            project: .none,
            start: .began(now.addingTimeInterval(-(19 * 86400 + 5 * 3600))),
            activity: .idle(since: SampleTime.at(3, 10), activeToday: Agents.notKnown(Duration.self)),
            lastActive: .known(SampleTime.at(3, 10)),
            exposure: .known(.anyDeviceOnYourNetwork)
        )
    }

    static func sampleRuns() throws -> [AgentRun] {
        try [claudeCode(), cursor(), codex(), openClaw()]
    }

    /// Checks a sentence against a frame's words in both readings, and that the frame draws them.
    static func expect(
        _ sentence: Sentence?,
        _ words: String,
        frame: String = listFrame,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        for kind in SentenceReading.Kind.allCases {
            #expect(sentence?.reading(kind).text == words, sourceLocation: sourceLocation)
        }
        #expect(try Frames.draws(words, in: frame), "\(frame) does not draw \(words)", sourceLocation: sourceLocation)
    }

    @Test func `the B6 status line`() throws {
        let status = try Sentence.agentsStatus(Self.sampleRuns(), context: AgentsWords.context)
        try Self.expect(status, "2 agents are working. 1 is idle, and 1 bot is always on.")
    }

    @Test func `the B6 agent rows: name, state, project and totals`() throws {
        let context = AgentsWords.context
        let rows: [(AgentRun, [String])] = try [
            (Self.claudeCode(), ["Claude Code", "Working for 50 min", "acme-api", "14 services, 2 new · sent 3.4 MB"]),
            (Self.cursor(), ["Cursor", "Working for 1 h 15 min", "storefront-web", "6 services · sent 1.1 MB"]),
            (
                Self.codex(),
                ["Codex", "Idle 22 min · active 1 h 35 min today", "infra-scripts", "4 services · sent 210 KB"]
            ),
        ]
        let totals = try [
            Agents.totals(14, new: 2, sent: 3_400_000), Agents.totals(6, sent: 1_100_000),
            Agents.totals(4, sent: 210_000),
        ]
        for ((run, words), totals) in zip(rows, totals) {
            try Self.expect(Sentence.agentName(run, context: context), words[0])
            try Self.expect(Sentence.agentState(run, now: Self.now, context: context), words[1])
            // The plain reading always quotes a project (the lead's ruling F5 on the review); the styled one is B6's.
            let project = Sentence.agentProject(run, context: context)
            #expect(project.reading(.styled).text == words[2])
            #expect(project.reading(.plain).text == "\u{201C}\(words[2])\u{201D}")
            #expect(try Frames.draws(words[2], in: Self.listFrame))
            try Self.expect(Sentence.serviceTotals(totals, context: context), words[3])
            #expect(Sentence.agentReach(run) == nil)
        }
    }

    /// The owner's decision of 30 December 2026 (M2-41). Where B6 has Cursor, the guide's day has a second session of
    /// Claude Code, in the same project and since the same time, which runs inside Cursor. The status line, which
    /// counts each run in its group, reads the same.
    @Test func `departure: a session of Claude Code inside Cursor stands where B6 draws Cursor`() throws {
        let context = AgentsWords.context
        let session = try Agents.run(
            Subjects.registered("Claude Code"),
            project: .named(ObservedString("storefront-web"), parent: nil),
            host: .recognized(BundledRegistry.entry(named: "Cursor")),
            start: .began(SampleTime.at(8, 47))
        )
        #expect(Sentence.agentName(session, context: context).text == "Claude Code")
        try Self.expect(Sentence.agentState(session, now: Self.now, context: context), "Working for 1 h 15 min")
        #expect(Sentence.agentPlace(session, context: context).reading(.styled).text
            == "storefront-web \u{B7} Inside Cursor")
        let guide = try CopyGuide.table(after: "**Actors today:**")
        let row = try #require(guide.first { $0.first == "Claude Code" && $0[3] == "storefront-web" })
        #expect(row[2] == "Working" && row[4] == "08:47" && row[5] == "5" && row[7] == "810 KB")
        #expect(guide.first { $0.first == "Cursor" }?[1] == "App with an agent inside")
        #expect(try !Frames.draws("5 services \u{B7} sent 810 KB", in: Self.listFrame))
        let status = try Sentence.agentsStatus(
            [Self.claudeCode(), session, Self.codex(), Self.openClaw()], context: context
        )
        try Self.expect(status, "2 agents are working. 1 is idle, and 1 bot is always on.")
    }

    @Test func `the B6 bot row: always on, its totals and its reach`() throws {
        let context = AgentsWords.context
        let openClaw = try Self.openClaw()
        try Self.expect(Sentence.agentName(openClaw, context: context), "OpenClaw")
        try Self.expect(Sentence.agentState(openClaw, now: Self.now, context: context), "Always on · 19 days")
        let totals = try Sentence.serviceTotals(Agents.totals(9, sent: 640_000), context: context)
        try Self.expect(totals, "9 services · sent 640 KB")
        try Self.expect(Sentence.agentReach(openClaw), "Reachable from your network")
    }

    @Test func `the B6 possible agent row`() throws {
        let aider = try Agents.aider()
        try Self.expect(Sentence.possibleAgentName(aider, context: AgentsWords.context), "aider")
        try Self.expect(Sentence.possibleAgentCaption(aider), "Talks to a model provider and runs other tools.")
    }

    @Test func `the B6 Apps and macOS rows`() throws {
        let context = AgentsWords.context
        let apps = try AppsSummary(
            apps: Agents.exact(12),
            onlineNow: Agents.exact(5),
            totals: Agents.totals(9, sent: 5_200_000)
        )
        try Self.expect(Sentence.appsTitle(apps, context: context), "Apps (12)")
        #expect(Sentence.appsTotals(apps, context: context)?.text == "5 online now · 9 services · sent 5.2 MB")
        try Self.expect(Sentence.macOSTitle, "macOS")
        let macOS = try Sentence.macOSTotals(Agents.totals(12, sent: 1_400_000), context: context)
        try Self.expect(macOS, "12 services · sent 1.4 MB")
    }

    /// Decision 98: where a browser connected is not kept, so the guide's Apps row counts 9 services, without Safari's.
    /// B6 is from before it. The words are the same; only the count differs.
    @Test func `departure: the B6 Apps row counts 9 services, where the frame has 17 (decision 98)`() throws {
        let guide = try CopyGuide.table(after: "**Actors today:**")
        let row = try #require(guide.first { $0.count == 9 && $0[1] == "Apps" })
        #expect(row[5] == "9" && row[7] == "5.2 MB")
        #expect(try Frames.draws("5 online now · 17 services · sent 5.2 MB", in: Self.listFrame))
        let before = try AppsSummary(
            apps: Agents.exact(12),
            onlineNow: Agents.exact(5),
            totals: Agents.totals(17, sent: 5_200_000)
        )
        try Self.expect(
            Sentence.appsTotals(before, context: AgentsWords.context),
            "5 online now · 17 services · sent 5.2 MB"
        )
    }

    // MARK: C5

    @Test func `the C5 title and evidence`() throws {
        let aider = try Agents.aider()
        let title = Sentence.classifyTitle(aider, context: AgentsWords.context)
        try Self.expect(title, "Is aider an AI agent?", frame: Self.sheetFrame)
        let evidence = Sentence.classifyEvidence(aider, context: AgentsWords.context)
        #expect(evidence.count == 2)
        try Self.expect(evidence.first, "It talks to a model provider (Anthropic).", frame: Self.sheetFrame)
        try Self.expect(evidence.last, "It runs other tools: git, pytest.", frame: Self.sheetFrame)
    }

    @Test func `the C5 choices, in its order, each with its consequence`() throws {
        let expected: [(String, String)] = [
            ("Agent", "Sight shows it with your agents."),
            ("Bot", "Like an agent, and it is expected to keep running."),
            ("Just an app", "Sight keeps watching it like any other app."),
            ("Ask me later", "Nothing changes for now."),
        ]
        #expect(PossibleAgentAnswer.allCases == [.agent, .bot, .justAnApp, .askMeLater])
        for (answer, (label, consequence)) in zip(PossibleAgentAnswer.allCases, expected) {
            try Self.expect(answer.label, label, frame: Self.sheetFrame)
            if answer == .agent {
                for kind in SentenceReading.Kind.allCases {
                    #expect(answer.consequence.reading(kind).text == consequence)
                }
            } else {
                try Self.expect(answer.consequence, consequence, frame: Self.sheetFrame)
            }
        }
    }

    /// The lead's ruling Q6 on M2-12: until scopes are given (A9), choosing Agent gives no scope.
    @Test func `departure: the C5 Agent consequence promises no scope (ruling Q6)`() throws {
        #expect(try Frames.draws("Sight gives it a scope and shows its sessions.", in: Self.sheetFrame))
        #expect(try !Frames.draws("Sight shows it with your agents.", in: Self.sheetFrame))
        #expect(PossibleAgentAnswer.agent.consequence.text == "Sight shows it with your agents.")
    }
}

// MARK: F3

extension AgentsGoldenTests {
    /// The copy guide's words for one of F3's states, split where the guide puts " · ".
    static func guide(_ state: String) throws -> [String] {
        let rows = try CopyGuide.table(after: "**State sheets.**")
        let row = try #require(rows.first { $0.first == "Agents (F3)" && $0.dropFirst().first == state })
        return try #require(row.last).components(separatedBy: " · ")
    }

    @Test func `the F3 empty state`() throws {
        let words = try Self.guide("Empty")
        #expect(words == ["No agents found.", "When you run one, it appears here by itself."])
        try Self.expect(AgentsNotice.empty.heading, words[0], frame: Self.statesFrame)
        try Self.expect(AgentsNotice.empty.detail, words[1], frame: Self.statesFrame)
        #expect(AgentsNotice.empty.caption == nil)
    }

    @Test func `the F3 very little state: the status line and the line that closes the list`() throws {
        let words = try Self.guide("Very little")
        #expect(words == ["1 agent is working.", "Bots and other agents appear here when they run."])
        let status = try Sentence.agentsStatus([Self.claudeCode()], context: AgentsWords.context)
        try Self.expect(status, words[0], frame: Self.statesFrame)
        try Self.expect(Sentence.agentsListComplete, words[1], frame: Self.statesFrame)
    }

    @Test func `the F3 unavailable state, kept only for finding possible agents (ruling Q7)`() throws {
        let words = try Self.guide("Unavailable")
        #expect(words.count == 4)
        let notice = AgentsNotice.possibleAgentsNeedNetworkVisibility
        try Self.expect(notice.heading, words[0], frame: Self.statesFrame)
        try Self.expect(notice.caption, words[3], frame: Self.statesFrame)
        // "Turn on" (words[2]) is a button, the view's, drawn only when it has something to do.
        #expect(words[2] == "Turn on")
    }

    /// The lead's re-ruling of Q7 (F3 on the review): once recognized agents show without network visibility, F3's
    /// detail misstates how Sight finds agents; the detail speaks of possible agents only.
    @Test func `departure: the F3 unavailable detail speaks of possible agents (Q7 re-ruled)`() throws {
        let frameWords = try Self.guide("Unavailable")[1]
        #expect(try Frames.draws(frameWords, in: Self.statesFrame))
        let words = "Sight finds possible agents by seeing which programs talk to model providers. "
            + "Turn on network visibility to see them."
        for kind in SentenceReading.Kind.allCases {
            #expect(AgentsNotice.possibleAgentsNeedNetworkVisibility.detail?.reading(kind).text == words)
        }
        #expect(try !Frames.draws(words, in: Self.statesFrame))
    }

    /// The lead's ruling Q7 on M2-12: the frame's reason is wrong for sessions, which need no network visibility.
    @Test func `departure: the F3 unavailable state for sessions has words of its own (ruling Q7)`() throws {
        let cases: [(AgentsNotice, String)] = [
            (.notVisibleYet, "Agents aren't visible yet."),
            (.registryRefused, "Sight couldn't read its list of agents, so it recognizes none."),
        ]
        for (notice, words) in cases {
            for kind in SentenceReading.Kind.allCases {
                #expect(notice.heading.reading(kind).text == words)
            }
            #expect(notice.detail == nil && notice.caption == nil)
            #expect(try !Frames.draws(words, in: Self.statesFrame))
        }
    }

    @Test func `the F3 very much state: the match count, the groups, their counts and the states`() throws {
        let context = AgentsWords.context
        let matched = Sentence.agentsMatched(28, of: 46, context: context)
        try Self.expect(matched, "28 of 46 agents and bots", frame: Self.statesFrame)
        try Self.expect(AgentGroup.working.title, "Working", frame: Self.statesFrame)
        try Self.expect(AgentGroup.idle.title, "Idle", frame: Self.statesFrame)
        try Self.expect(Sentence.agentsShown(6, of: 9, context: context), "6 of 9", frame: Self.statesFrame)
        try Self.expect(Sentence.agentsShown(22, of: 31, context: context), "22 of 31", frame: Self.statesFrame)
        let claude = try Subjects.registered("Claude Code")
        let working = try Agents.run(claude, start: .began(Self.now.addingTimeInterval(-65 * 60)))
        let state = Sentence.agentState(working, now: Self.now, context: context)
        try Self.expect(state, "Working for 1 h 5 min", frame: Self.statesFrame)
        for minutes in [14, 41, 125] {
            let since = Self.now.addingTimeInterval(TimeInterval(-minutes * 60))
            let idle = try Agents.run(
                claude,
                activity: .idle(since: since, activeToday: Agents.notKnown(Duration.self)),
                lastActive: .known(since)
            )
            let words = minutes == 125 ? "Idle 2 h 5 min" : "Idle \(minutes) min"
            try Self.expect(Sentence.agentState(idle, now: Self.now, context: context), words, frame: Self.statesFrame)
        }
    }

    @Test func `the F3 offline state: when the bot was last active, in the frame's 24-hour time`() throws {
        let openClaw = try Self.openClaw()
        let context = Formats24.context
        let last = Sentence.lastActive(openClaw, now: Self.now, context: context)
        try Self.expect(last, "Last active 03:10", frame: Self.statesFrame)
        let state = Sentence.agentState(openClaw, now: Self.now, context: context)
        try Self.expect(state, "Always on · 19 days", frame: Self.statesFrame)
    }

    /// The copy guide's §7: times follow the person's system format, so a US English Mac reads "3:10 AM".
    @Test func `departure: the last active time follows the system's format`() throws {
        let sentence = try Sentence.lastActive(Self.openClaw(), now: Self.now, context: AgentsWords.context)
        let text = try #require(sentence).text
        // The system's own space stands before "AM", as `ConnectionRowTests` reads it.
        #expect(text.hasPrefix("Last active 3:10") && text.hasSuffix("AM"))
        #expect(try !Frames.draws(text, in: Self.statesFrame))
    }
}
