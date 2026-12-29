// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import Testing

/// What a person is told where nothing says where an agent's session connected: that it is Sight's doing, and why. It
/// is never said with silence, nor in words that call the agent a browser (`../decisions.md` #98).
struct UnkeptPlacesWordsTests {
    static let every: [UnkeptPlaces] = [.treatedAsBrowser(.listedSignature), .notToldInTime, .noReasonNow]

    /// Each ground there can be to treat a session's program as a browser.
    static let grounds = UnkeptPlaces.BrowserGround.allCases.map(UnkeptPlaces.treatedAsBrowser)

    /// An agent by the person's word, named as observed.
    static func told(_ name: String) throws -> Subject {
        try Subject(
            id: ActorID(),
            session: SessionID(),
            kind: .agent,
            name: .observed(ObservedString(name)),
            basis: Subject.Basis(strength: .observed, rule: nil, sessionRootRunning: .known(true))
        )
    }

    static func page(_ why: UnkeptPlaces, _ agent: Subject, _ kind: SentenceReading.Kind = .styled) -> String {
        Sentence.placesNotKept(why, of: agent, context: Words.context).reading(kind).text
    }

    static func row(_ agent: Subject, _ kind: SentenceReading.Kind = .styled) -> String {
        Sentence.treatedAsBrowser(agent, context: Words.context).reading(kind).text
    }

    /// Sight does not see who opened a connection, so each says what the session was connected to and none that it
    /// connected.
    @Test func `a session's page says why it has no places`() throws {
        let agent = try Self.told("Example Browser")
        #expect(Self.every.map { Self.page($0, agent) } == [
            "Sight treats Example Browser as a browser, so it doesn't keep what this session was connected to. "
                + "Its times are kept, and its amounts where Sight could see them.",
            "Sight couldn't check in time which program started this session, "
                + "so it didn't keep what the session was connected to.",
            "Sight didn't keep what this session was connected to.",
        ])
    }

    @Test func `the reason is said where there is one`() {
        #expect(Self.every.map { Sentence.whyTreatedAsBrowser($0)?.text }
            == ["Its signature is on Sight's list of browsers.", nil, nil])
    }

    /// An app says of itself that it opens web links, and that is no reason (`../decisions.md` #175). The last one
    /// stands for an earlier default browser too, so it does not say that the person added the app.
    @Test func `each ground is said in its own words, and the page's sentence is the same for all`() throws {
        #expect(Self.grounds.map { Sentence.whyTreatedAsBrowser($0)?.text } == [
            "Its signature is on Sight's list of browsers.",
            "It's part of your default browser.",
            "It's part of an app on your list of browsers.",
        ])
        let agent = try Self.told("Example Browser")
        #expect(Set(Self.grounds.map { Self.page($0, agent) }).count == 1)
    }

    @Test func `the agent's row in the list says it too`() throws {
        #expect(try Self.row(Self.told("Example Browser"))
            == "Sight treats Example Browser as a browser and doesn't keep what it's connected to.")
    }

    /// Only what Sight does is said, and of a session whose first program was not known not even that word.
    @Test func `no sentence says that an agent is a browser`() throws {
        let agent = try Self.told("Example Agent")
        for why in Self.every {
            let said = Self.page(why, agent)
            #expect(!said.contains("is a browser"))
            #expect(said.contains("browser") == (Sentence.whyTreatedAsBrowser(why) != nil))
        }
        #expect(!Self.row(agent).contains("is a browser"))
    }

    /// The name a program gave itself goes through the name rules, as in every sentence that has one.
    @Test func `a name that would read as Sight's words is quoted`() throws {
        let words = "a safe app. Nothing"
        let agent = try Self.told(words)
        for kind in SentenceReading.Kind.allCases {
            for said in [Self.page(.treatedAsBrowser(.listedSignature), agent, kind), Self.row(agent, kind)] {
                #expect(said.hasPrefix("Sight treats \u{201C}\(words)\u{201D} as a browser"), "\(said)")
            }
        }
    }

    // MARK: The session's sentence

    static func summary(_ connections: Figure<Int>, commands: Figure<Int>) throws -> String? {
        let summary = try SessionSummary(
            subject: told("Example Browser"),
            services: Figure(notKnown: .notCovered),
            newServices: Figure(notKnown: .notCovered),
            addresses: Figure(notKnown: .notCovered),
            connections: connections,
            sent: Figure(exactly: 3_400_000),
            received: Figure(exactly: 61_000_000),
            commands: commands
        )
        return Sentence.sessionSummary(summary, depth: .glance, context: Words.context)?.reading(.styled).text
    }

    @Test func `the sentence says how many connections there were where no place is kept`() throws {
        #expect(try Self.summary(Figure(exactly: 8), commands: Figure(exactly: 212))
            == "In this session Example Browser had 8 connections, sent 3.4 MB, received 61 MB, and ran 212 commands.")
        let said: [(Figure<Int>, String)] = [
            (Figure(exactly: 1), "had 1 connection, sent 3.4 MB, and received 61 MB"),
            (Figure(counting: 8, weakest: .sampled), "had at least 8 connections, sent 3.4 MB, and received 61 MB"),
            (Figure(notKnown: .notReported), "sent 3.4 MB and received 61 MB"),
        ]
        for (connections, words) in said {
            #expect(try Self.summary(connections, commands: Figure(notKnown: .notCovered))
                == "In this session Example Browser \(words).")
        }
    }
}
