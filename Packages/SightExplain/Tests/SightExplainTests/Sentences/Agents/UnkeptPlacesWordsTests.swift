// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import Testing

/// What a person is told where nothing says where an agent's session connected: that it is Sight's doing, and why. It
/// is never said with silence, nor in words that call the agent a browser (`../decisions.md` #98).
struct UnkeptPlacesWordsTests {
    static let every: [UnkeptPlaces] = [
        .treatedAsBrowser(.opensWebLinks), .treatedAsBrowser(.listedSignature), .notToldInTime, .noReasonNow,
    ]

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
        let treated = "Sight treats Example Browser as a browser, so it doesn't keep what this session was connected "
            + "to. Its times are kept, and its amounts where Sight could see them."
        #expect(Self.every.map { Self.page($0, agent) } == [
            treated,
            treated,
            "Sight couldn't check in time which program started this session, so it didn't keep what the session was "
                + "connected to.",
            "Sight didn't keep what this session was connected to.",
        ])
    }

    @Test func `the reason is said where there is one`() {
        #expect(Self.every.map { Sentence.whyTreatedAsBrowser($0)?.text } == [
            "It's part of an app that macOS lists as able to open web links.",
            "Its signature is on Sight's list of browsers.",
            nil,
            nil,
        ])
    }

    @Test func `the agent's row in the list says it too`() throws {
        #expect(try Self.row(Self.told("Example Browser"))
            == "Sight treats Example Browser as a browser and doesn't keep what it is connected to.")
    }

    @Test func `where the recent ones are shown is said with its limit`() {
        #expect(Sentence.recentConnectionsInNetwork.text
            == "Recent connections are shown in Network for up to ten minutes after they end.")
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
