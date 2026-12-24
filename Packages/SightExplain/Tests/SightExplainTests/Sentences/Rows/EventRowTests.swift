// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import Testing

/// The 4× row of an event that is not a connection (B4: a session start, the read of a credentials file): its Actor
/// column and its phrase, "—" where a connection has a destination and amounts, "Not a connection" for its verdict, and
/// the strip's Who and sentence, which are the only fields it has (views.md §13.12).
struct EventRowTests {
    static let acmeAPI = ObservedString("acme-api")

    static func start(
        _ subject: Subject, project: Observed<ObservedString> = .known(acmeAPI), at time: Date = SampleTime.at(9, 12)
    ) throws -> SessionStart {
        try SessionStart(subject: subject, project: project, start: time)
    }

    /// An agent with a session, named as observed.
    static func observedAgent(_ name: String) throws -> Subject {
        try Subject(
            id: ActorID(),
            session: SessionID(),
            kind: .agent,
            name: .observed(ObservedString(name)),
            basis: Subject.Basis(strength: .observed, rule: nil, sessionRootRunning: .known(true))
        )
    }

    static func read(_ subject: Subject, _ thing: SensitiveThing = .awsCredentials) -> SensitiveRead {
        SensitiveRead(subject: subject, thing: thing, time: SampleTime.at(9, 39))
    }

    /// Every part of a row in the styled reading, to compare whole.
    static func cells(_ row: EventRow) -> [String] {
        [
            row.actor.reading(.styled).text, row.what.reading(.styled).text, row.sentence.reading(.styled).text,
            row.who.reading(.styled).text, row.destination.reading(.styled).text, row.amount,
            row.verdict.text,
        ]
    }

    // MARK: The guide's rows

    @Test func `a session start reads as B4's row and the guide's sentence`() throws {
        let agent = try Subjects.registered("Claude Code")
        let row = try EventRow(Self.start(agent), context: Words.context)
        #expect(Self.cells(row) == [
            "Claude Code", "Started working in acme-api", "Claude Code started working in acme-api.",
            "Claude Code · acme-api", "\u{2014}", "\u{2014}", "Not a connection",
        ])
        try #expect(row.sentence.text == CopyGuide.pattern("Session start"))
        #expect(row.verdict == .notAConnection)
    }

    @Test func `the read of the credentials file reads as B4's row and the guide's sentence`() throws {
        let agent = try Subjects.registered("Claude Code")
        let row = EventRow(Self.read(agent), context: Words.context)
        #expect(Self.cells(row) == [
            "Claude Code", "Read your AWS credentials file", "Claude Code read your AWS credentials file.",
            "Claude Code", "\u{2014}", "\u{2014}", "Not a connection",
        ])
        try #expect(row.sentence.text == CopyGuide.pattern("Sensitive read"))
    }

    /// A thing read is named by its kind and nothing else: no path, no file name, nothing read (hard rule 5).
    @Test(arguments: SensitiveThing.allCases)
    func `a read names the thing by its kind and never by a path`(thing: SensitiveThing) throws {
        let agent = try Subjects.registered("Claude Code")
        let row = EventRow(Self.read(agent, thing), context: Words.context)
        for text in Self.cells(row) {
            #expect(!text.contains("/") && !text.contains("~"), "\(text)")
        }
        let pattern = Sentence.sensitiveRead(Self.read(agent, thing), depth: .detail, context: Words.context)
        #expect(row.what.text == pattern.text)
    }

    // MARK: Names

    /// The Actor column and the strip's Who name the actor as the sentences do, so no name can pass for another.
    @Test func `a program that calls itself You is a program named You`() throws {
        let you = try Subjects.observed("You", kind: .program)
        let row = EventRow(Self.read(you), context: Words.context)
        #expect(row.actor.reading(.plain).text == "A program named You")
        #expect(row.who.reading(.plain).text == "A program named You")
        #expect(row.sentence.text == "A program named You read your AWS credentials file.")
    }

    @Test func `a program left over from a session is named so, never as the agent`() throws {
        let left = try Subjects.registered("Claude Code", rootRunning: .known(false))
        let row = EventRow(Self.read(left), context: Words.context)
        #expect(row.actor.reading(.plain).text == "A program left over from Claude Code's session")
        #expect(row.sentence.text == "A program left over from Claude Code's session read your AWS credentials file.")
        #expect(row.kind == .program)
        // The start of the session is its agent's, whatever runs of it now.
        let start = try EventRow(Self.start(left), context: Words.context)
        #expect(start.actor.text == "Claude Code" && start.kind == .agent)
    }

    /// A session names its agent itself, whether or not its root still runs; the project stands as a place.
    @Test func `a session start names its agent, and an agent of two words is quoted in the plain reading`() throws {
        let agent = try Self.observedAgent("Zed Bob")
        let row = try EventRow(Self.start(agent), context: Words.context)
        #expect(row.actor.reading(.plain).text == "\u{201C}Zed Bob\u{201D}")
        #expect(row.actor.reading(.styled).text == "Zed Bob")
        #expect(row.who.reading(.plain).text == "\u{201C}Zed Bob\u{201D} · acme-api")
        #expect(row.who.reading(.styled).text == "Zed Bob · acme-api")
        #expect(row.what.reading(.plain).text == "Started working in acme-api")
    }

    @Test func `the actor and the project are names with places, and the dashes and verdict are none`() throws {
        let agent = try Subjects.registered("Claude Code")
        let row = try EventRow(Self.start(agent), context: Words.context)
        func slots(_ sentence: Sentence) -> [NameSpan.Slot] {
            sentence.reading(.styled).names.map(\.slot)
        }
        #expect(slots(row.actor) == [.actor])
        #expect(slots(row.what) == [.project])
        #expect(slots(row.who) == [.actor, .project])
        #expect(slots(row.destination).isEmpty)
        #expect(!row.amount.isEmpty)
    }

    /// The project cannot be read, so Who is the agent alone, as at 1×.
    @Test(arguments: [Observed<ObservedString>.unknown(.notReported), .unknown(.notCovered)])
    func `with no project known, Who is the agent alone`(project: Observed<ObservedString>) throws {
        let agent = try Subjects.registered("Claude Code")
        let row = try EventRow(Self.start(agent, project: project), context: Words.context)
        #expect(row.who.reading(.plain).text == "Claude Code")
        #expect(row.what.reading(.plain).text == "Started working")
        #expect(row.sentence.reading(.plain).text == "Claude Code started working.")
    }

    // MARK: Nothing else

    /// The row's words never change what a sentence says: its sentence is the pattern's, its phrase the pattern's at
    /// 4×.
    @Test func `the row's sentence and phrase are the patterns' own`() throws {
        let agent = try Subjects.registered("Claude Code")
        let begin = try Self.start(agent)
        let row = EventRow(begin, context: Words.context)
        for kind in [SentenceReading.Kind.plain, .styled] {
            #expect(row.sentence.reading(kind) == Sentence.sessionStart(begin, depth: .glance, context: Words.context)
                .reading(kind))
            #expect(row.what.reading(kind) == Sentence.sessionStart(begin, depth: .detail, context: Words.context)
                .reading(kind))
        }
    }

    @Test func `printing a row gives a placeholder, never its words`() throws {
        let agent = try Subjects.registered("Claude Code")
        let row = EventRow(Self.read(agent), context: Words.context)
        #expect(!"\(row)".contains("Claude"))
        #expect(!String(reflecting: row).contains("credentials"))
    }
}
