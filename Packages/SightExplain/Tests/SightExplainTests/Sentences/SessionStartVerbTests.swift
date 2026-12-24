// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import Testing

/// What a session's start says by the verb of its day: on a day no source of which counts what a connection carries,
/// that the agent started, and nothing of its being at work.
struct SessionStartVerbTests {
    static func start(_ project: Observed<ObservedString> = .known(ObservedString("acme-api"))) throws -> SessionStart {
        try SessionStart(subject: Subjects.registered("Claude Code"), project: project, start: SampleTime.at(9, 12))
    }

    static func text(_ start: SessionStart, _ verb: ConnectionVerb, _ depth: Depth) -> String {
        Sentence.sessionStart(start, verb: verb, depth: depth, context: Words.context).text
    }

    /// Proposals: the copy guide has the first form alone.
    @Test func `each verb has its words, with a project and without`() throws {
        let known = try Self.start()
        let unknown = try Self.start(.unknown(.notCovered))
        #expect(Self.text(known, .talking, .glance) == "Claude Code started working in acme-api.")
        #expect(Self.text(unknown, .talking, .glance) == "Claude Code started working.")
        #expect(Self.text(known, .connected, .glance) == "Claude Code started in acme-api.")
        #expect(Self.text(unknown, .connected, .glance) == "Claude Code started.")
        for depth in [Depth.detail, .inspect] {
            #expect(Self.text(known, .talking, depth) == "Started working in acme-api")
            #expect(Self.text(unknown, .talking, depth) == "Started working")
            #expect(Self.text(known, .connected, depth) == "Started in acme-api")
            #expect(Self.text(unknown, .connected, depth) == "Started")
        }
    }

    /// The project stands as a place in either form, quoted by the same rules.
    @Test func `the names are the same whichever the verb`() throws {
        let start = try Self.start(.known(ObservedString("acme. Held: Codex")))
        #expect(Self.text(start, .connected, .glance) == "Claude Code started in \u{201C}acme. Held: Codex\u{201D}.")
        for verb in ConnectionVerb.allCases {
            let reading = Sentence.sessionStart(start, verb: verb, depth: .glance, context: Words.context)
                .reading(.styled)
            #expect(reading.names.map(\.slot) == [.actor, .project])
        }
    }

    /// The row and its strip say one thing, and Who is as on any day.
    @Test(arguments: ConnectionVerb.allCases)
    func `a row has the verb's words at both depths`(_ verb: ConnectionVerb) throws {
        let start = try Self.start()
        let row = EventRow(start, verb: verb, context: Words.context)
        #expect(row.sentence.text == Self.text(start, verb, .glance))
        #expect(row.what.text == Self.text(start, verb, .detail))
        #expect(row.who.text == "Claude Code · acme-api")
    }
}

// A session's start in the copy guide's words, for the tests of what does not go by the verb.

extension Sentence {
    static func sessionStart(_ start: SessionStart, depth: Depth, context: SentenceContext) -> Sentence {
        sessionStart(start, verb: .talking, depth: depth, context: context)
    }
}

extension EventRow {
    init(_ start: SessionStart, context: SentenceContext) {
        self.init(start, verb: .talking, context: context)
    }
}
