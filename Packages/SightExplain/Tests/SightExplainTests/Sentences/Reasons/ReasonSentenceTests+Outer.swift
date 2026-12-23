// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
@testable import SightExplain
import Testing

/// The reason of a session that started the program and whose limits gave the verdict (`ReasonCode.outerSession`): "It
/// was started in a session of Claude Code, whose limits apply too." The enclosing agent is named as every actor is
/// (`SentenceName.actorPhrase`), so a name with a bracket or punctuation, or one that reads as another's, is still
/// said, as "a program named …" or in quotation marks; only a name with nothing readable falls back to what the
/// enclosing actor is, and no actor given to "another session".
extension ReasonSentenceTests {
    static func started(in session: String) -> String {
        "It was started in a session of \(session), whose limits apply too."
    }

    /// A registry entry whose name holds a bracket, as a data file may give one.
    static func bracketedAgent() throws -> Subject {
        let json = """
        {"schema":1,"kind":"agents","sequence":1,"updated":"2026-12-10","agents":[\
        {"key":"example-beta","name":"Example Agent (Beta)","vendor":"Example Vendor","kind":"agent",\
        "surface":"cli","sessionRoot":true,"match":[{"kind":"codeSignature","teamId":"EXAMPLETM1",\
        "signingId":"com.example.beta"}],"modelHosts":["api.beta.example"],"defaultScope":"coding-agent"}]}
        """
        let registry = try AgentRegistry(decoding: Array(json.utf8))
        let entry = try #require(registry.entries.first, "the fixture registry was refused")
        return try Subject(
            id: ActorID(),
            session: SessionID(),
            kind: .agent,
            name: .registered(entry),
            basis: Subject.Basis(strength: .observed, rule: .codeSignature, sessionRootRunning: .known(true))
        )
    }

    @Test func `with the enclosing agent named, it is named by the actor rule`() throws {
        let outer = try Subjects.registered("Claude Code")
        let sentence = try Self.sentence(.outerSession, outer: outer)
        #expect(sentence.text == Self.started(in: "Claude Code"))
        let reading = sentence.reading(.styled)
        let span = try #require(reading.names.first)
        #expect(reading.names.count == 1)
        #expect(String(reading.text[span.range]) == "Claude Code")
        #expect(span.slot == .agent)
        #expect(span.origin == .dataFile)
    }

    /// The case a person needs the name for: a registry name with a bracket reads whole, in both readings, and is not
    /// replaced by "an agent's session".
    @Test func `a registry name with a bracket is named`() throws {
        let sentence = try Self.sentence(.outerSession, outer: Self.bracketedAgent())
        for kind in SentenceReading.Kind.allCases {
            #expect(sentence.reading(kind).text == Self.started(in: "Example Agent (Beta)"), "\(kind)")
        }
        #expect(sentence.reading(.plain).names.first?.origin == .dataFile)
    }

    /// Names as the actor rule words them, in the plain and in the styled reading: a name of more than one word is
    /// quoted in the plain reading, one with punctuation in both, and one that reads as another's is "a program
    /// named …".
    @Test(arguments: [
        ("Zed", "Zed", "Zed"),
        ("Zed Bob", "\u{201C}Zed Bob\u{201D}", "Zed Bob"),
        ("Dr. Cleaner", "\u{201C}Dr. Cleaner\u{201D}", "\u{201C}Dr. Cleaner\u{201D}"),
        ("You", "a program named You", "a program named You"),
        ("macOS", "a program named macOS", "a program named macOS"),
        ("Held: Codex", "a program named \u{201C}Held: Codex\u{201D}", "a program named \u{201C}Held: Codex\u{201D}"),
        ("Zed (beta)", "\u{201C}Zed (beta)\u{201D}", "Zed (beta)"),
    ])
    func `an observed name is worded as every actor's name is`(
        _ name: String,
        _ plain: String,
        _ styled: String
    ) throws {
        let sentence = try Self.sentence(.outerSession, outer: Subjects.observed(name, kind: .agent))
        #expect(sentence.reading(.plain).text == Self.started(in: plain))
        #expect(sentence.reading(.styled).text == Self.started(in: styled))
        #expect(sentence.reading(.plain).names.count == 1)
        #expect(sentence.reading(.plain).names.first?.origin == .observed)
        #expect(sentence.reading(.plain).names.first?.slot == .agent)
    }

    /// The reviewer's names: an agent that is called "an agent", "a bot" or "another" reads as itself, never as the
    /// fallback for an actor with no name to show.
    @Test(arguments: ["an agent", "a bot", "another"])
    func `an agent named like the fallback is told from the fallback`(_ name: String) throws {
        let named = try Self.sentence(.outerSession, outer: Subjects.observed(name, kind: .agent))
        #expect(named.reading(.styled).text == Self.started(in: name))
        let fallbacks = try [
            Self.text(.outerSession, outer: Subjects.observed("\u{200B}", kind: .agent)),
            Self.text(.outerSession, outer: Subjects.bot("\u{200B}")),
            Self.text(.outerSession),
        ]
        #expect(!fallbacks.contains(named.reading(.styled).text))
        #expect(!fallbacks.contains(named.reading(.plain).text))
    }

    /// Only a name with nothing readable falls back to what the enclosing actor is.
    @Test func `a name with nothing readable is replaced by the kind of the enclosing actor`() throws {
        let agent = try Self.sentence(.outerSession, outer: Subjects.observed("\u{200B}", kind: .agent))
        #expect(agent.text == "It was started in an agent's session, whose limits apply too.")
        #expect(agent.reading(.plain).names.isEmpty)
        let bot = try Self.sentence(.outerSession, outer: Subjects.bot("\u{200B}\u{200B}"))
        #expect(bot.text == "It was started in a bot's session, whose limits apply too.")
    }

    /// A session's root is the agent itself, so the enclosing agent is named whether or not its root still runs.
    @Test func `the enclosing agent is named whether or not its root still runs`() throws {
        for root in [Observed<Bool>.known(false), .unknown(.notReported)] {
            let outer = try Subjects.registered("Claude Code", rootRunning: root)
            #expect(try Self.text(.outerSession, outer: outer) == Self.started(in: "Claude Code"))
        }
    }

    /// The verdict may come from the outer session's pause or Stop rule as much as from its scope (decision #50 e,
    /// policy-engine §8.2), so the sentence says "limits", never "scope" and never "its", which reads as the
    /// connection's own. And the outer session is named where its limits are as strict as the connection's own too
    /// (policy-engine §2), so it never says they are stricter.
    @Test func `the enclosing session's limits are not called its scope, nor stricter`() throws {
        let outer = try Subjects.registered("Claude Code")
        for words in try [Self.text(.outerSession), Self.text(.outerSession, outer: outer)] {
            #expect(!words.contains("scope"), "\(words)")
            #expect(!words.contains("stricter"), "\(words)")
            #expect(words.contains("limits apply too"))
        }
    }
}
