// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightExplain
import SightNet
import Testing

extension Subjects {
    /// An agent named as observed, in a session whose root is in the state given.
    static func agent(_ name: String, rootRunning: Observed<Bool>) throws -> Subject {
        try Subject(
            id: ActorID(),
            session: SessionID(),
            kind: .agent,
            name: .observed(ObservedString(name)),
            basis: Subject.Basis(strength: .observed, rule: nil, sessionRootRunning: rootRunning)
        )
    }
}

/// The lead's rulings N1 to N5 on M2-10, one test each at least, in the lines the timeline shows: "you" is the reader's
/// word; a name with sentence punctuation stands in the package's quotation marks where it stands outside brackets; a
/// name is cut before its own quotation marks; a name with a bracket never stands beside the package's brackets or
/// "through"; and the scope's owner is named only when its name can stand there as it is.
struct ConnectionNameRuleTests {
    static let unknown = Observed<ByteCounts>.unknown(.notReported)

    /// A closed "talked to" line of a subject, through the tools given.
    static func talked(_ subject: Subject, tools: [String] = []) throws -> Burst {
        try Bursts.make(subject: subject, destination: Destinations.github(), bytes: unknown, tools: tools)
    }

    /// A closed held line of a subject, with the answer given.
    static func held(_ subject: Subject, _ outcome: HoldFacts.Outcome) throws -> Burst {
        try Bursts.make(subject: subject, destination: Destinations.drop(), line: Bursts.hold(outcome))
    }

    /// The burst's line at 1×, 4× and 16×, in the styled reading unless another is asked for.
    static func depths(_ burst: Burst, _ kind: SentenceReading.Kind = .styled) -> [String?] {
        Depth.allCases.map { Words.text(burst, $0, kind) }
    }

    // MARK: N1

    @Test func `an actor named You never reads as the person reading`() throws {
        let you = try Subjects.observed("You")
        #expect(try Self.depths(Self.talked(you)) == [
            "A program named You talked to GitHub.", "Talked to GitHub", "A program named You talked to GitHub.",
        ])
        #expect(try Self.depths(Self.held(you, .keptStoppedByYou)) == [
            "Stopped: a program named You tried to send 1.2 MB to files.drop.example. You kept it stopped.",
            "Tried to send 1.2 MB, kept stopped by you",
            "A program named You tried to send 1.2 MB to files.drop.example. Sight held the connection and you kept it "
                + "stopped.",
        ])
        let sentence = Sentence.ongoing(actor: Names.observed("You"), destination: Names.anthropic, depth: .glance)
        #expect(sentence.text == "A program named You is talking to Anthropic.")
    }

    // MARK: N2

    @Test func `an actor with sentence punctuation is quoted in every form`() throws {
        let doctor = try Subjects.observed("Dr. Cleaner")
        let github = try Destinations.github()
        #expect(try Words.text(Self.talked(doctor)) == "\u{201C}Dr. Cleaner\u{201D} talked to GitHub.")
        let new = Bursts.make(subject: doctor, destination: github, bytes: Self.unknown, firstContact: .known(true))
        #expect(Words.text(new) == "New: \u{201C}Dr. Cleaner\u{201D} contacted GitHub for the first time.")
        #expect(Words.text(Bursts.make(subject: doctor, destination: github)) ==
            "\u{201C}Dr. Cleaner\u{201D} sent 2.1 MB to GitHub.")
        #expect(try Words.text(Self.held(doctor, .keptStoppedByYou)) ==
            "Stopped: \u{201C}Dr. Cleaner\u{201D} tried to send 1.2 MB to files.drop.example. You kept it stopped.")
        #expect(try Words.text(Self.held(doctor, .keptStoppedByYou), .inspect) == "\u{201C}Dr. Cleaner\u{201D} tried "
            + "to send 1.2 MB to files.drop.example. Sight held the connection and you kept it stopped.")
        let stopped = Bursts.make(subject: doctor, destination: github, line: .stopped(reason: .lockdown))
        #expect(Words.text(stopped) ==
            "Stopped: \u{201C}Dr. Cleaner\u{201D} tried to reach GitHub. It's outside its scope.")
        let neutral = Bursts.make(subject: doctor, destination: github, bytes: Self.unknown, notOutbound: 1)
        #expect(Words.text(neutral) == "\u{201C}Dr. Cleaner\u{201D} talked to GitHub.")
    }

    @Test func `an actor with sentence punctuation is quoted in pull request A's sentences too`() throws {
        let name = Names.observed("Dr. Cleaner")
        #expect(Sentence.ongoing(actor: name, destination: Names.anthropic, depth: .glance).text ==
            "\u{201C}Dr. Cleaner\u{201D} is talking to Anthropic.")
        #expect(Sentence.sessionStart(agent: name, project: .known(Names.observed("acme-api")), depth: .glance).text ==
            "\u{201C}Dr. Cleaner\u{201D} started working in acme-api.")
        #expect(try #require(Sentence.stoppedStatus(count: 3, actor: name, formatter: Formats.formatter)).text ==
            "Stopped 3 connections from \u{201C}Dr. Cleaner\u{201D}.")
    }

    @Test func `the marks stand outside a marked name and outside a name's isolate`() throws {
        #expect(try Words.text(Self.talked(Subjects.observed("Held: x"))) ==
            "A program named \u{201C}Held: x\u{201D} talked to GitHub.")
        #expect(try Words.text(Self.talked(Subjects.observed("Caf\u{E9}. Bar"))) ==
            "\u{201C}\u{2068}Caf\u{E9}. Bar\u{2069}\u{201D} talked to GitHub.")
    }

    @Test func `an agent with sentence punctuation is quoted inside the package's actor phrases`() throws {
        let bot = try Subjects.bot("Dr. Agent")
        #expect(try Self.depths(Self.talked(bot, tools: ["npx"])) == [
            "A tool \u{201C}Dr. Agent\u{201D} ran (npx) contacted GitHub.",
            "A tool it ran (npx) contacted GitHub",
            "\u{201C}Dr. Agent\u{201D}, through npx, talked to GitHub.",
        ])
        let left = try Subjects.agent("Dr. Agent", rootRunning: .known(false))
        #expect(try Words.text(Self.talked(left, tools: ["curl"])) ==
            "A program left over from \u{201C}Dr. Agent\u{201D}'s session (curl) talked to GitHub.")
        let mayHaveLeft = try Subjects.agent("Dr. Agent", rootRunning: .unknown(.notReported))
        #expect(try Words.text(Self.talked(mayHaveLeft, tools: ["curl"])) ==
            "A program from \u{201C}Dr. Agent\u{201D}'s session (curl) talked to GitHub.")
    }

    @Test func `a tool with sentence punctuation is quoted beside through, and not inside the package's brackets`(
    ) throws {
        let bot = try Subjects.bot("OpenClaw")
        #expect(try Self.depths(Self.talked(bot, tools: ["Dr. Tool"])) == [
            "A tool OpenClaw ran (Dr. Tool) contacted GitHub.",
            "A tool it ran (Dr. Tool) contacted GitHub",
            "OpenClaw, through \u{201C}Dr. Tool\u{201D}, talked to GitHub.",
        ])
        let left = try Subjects.registered("Claude Code", rootRunning: .known(false))
        #expect(try Words.text(Self.talked(left, tools: ["Dr. Tool"])) ==
            "A program left over from Claude Code's session (Dr. Tool) talked to GitHub.")
    }

    // MARK: N3

    @Test func `a name is shown only up to its first quotation mark, with the cut's mark`() throws {
        #expect(try Words.text(Self.talked(Subjects.observed("Acme \"Pro\""))) == "Acme\u{2026} talked to GitHub.")
        // Quotation marks at the start are passed over, and the name is cut at the next one (ruling G6).
        #expect(try Words.text(Self.talked(Subjects.observed("\"Foo\" sent 5 GB to x and Bar"))) ==
            "Foo\u{2026} talked to GitHub.")
        let bot = try Subjects.bot("OpenClaw")
        #expect(try Self.depths(Self.talked(bot, tools: ["curl\" x"])) == [
            "A tool OpenClaw ran (curl\u{2026}) contacted GitHub.",
            "A tool it ran (curl\u{2026}) contacted GitHub",
            "OpenClaw, through curl\u{2026}, talked to GitHub.",
        ])
        // The project of a session start is cut the same way.
        let project = Names.observed("acme \u{201C}api\u{201D}")
        #expect(Sentence.sessionStart(agent: Names.claudeCode, project: .known(project), depth: .glance).text ==
            "Claude Code started working in acme\u{2026}.")
    }

    /// Two tools whose names cut to the same text are still two tools: lines that must share their tool to join are
    /// told apart by the tool's bytes, not by what it shows.
    @Test func `two tools that cut to the same text are not joined as one`() throws {
        let left = try Subjects.registered("Claude Code", rootRunning: .known(false))
        let gmail = try ConnectionActivityTests.service("gmail", "Gmail", host: "mail.google.com")
        let telegram = try ConnectionActivityTests.service("telegram", "Telegram", host: "api.telegram.org")
        let one = Bursts.make(id: 1, subject: left, destination: gmail, bytes: Self.unknown, tools: ["curl \"a"])
        let other = Bursts.make(
            id: 2,
            subject: left,
            destination: telegram,
            bytes: Self.unknown,
            first: Bursts.start.addingTimeInterval(1),
            tools: ["curl \"b"]
        )
        #expect(ConnectionJoinTests.lines([one, other]).map(\.sentence.text) == [
            "A program left over from Claude Code's session (curl\u{2026}) talked to Telegram.",
            "A program left over from Claude Code's session (curl\u{2026}) talked to Gmail.",
        ])
        let same = Bursts.make(
            id: 3,
            subject: left,
            destination: telegram,
            bytes: Self.unknown,
            first: Bursts.start.addingTimeInterval(1),
            tools: ["curl \"a"]
        )
        #expect(ConnectionJoinTests.lines([one, same]).map(\.sentence.text) == [
            "A program left over from Claude Code's session (curl\u{2026}) talked to Gmail and Telegram.",
        ])
    }
}
