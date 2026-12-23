// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

// Which of the programs in an app's bundle do the app's own work (docs/engineering/actors-and-agents.md §5): its
// helpers do, and a shell, an interpreter or a launcher it ships never does, since it runs whatever it is given. And
// what has ended counts as what runs.

private typealias Fixture = PossibleAgentFixture
private typealias Evidence = PossibleAgentEvidenceTests

@Suite("The programs in an app's bundle, and those that have ended")
struct PossibleAgentBundleTests {
    static let contacts: [PossibleAgentEvidenceTests.Row] = [
        .init(
            name: "an interpreter in the bundle that the app started",
            program: .chat,
            below: Fixture.tools() + [Fixture.process(210, .inChat("node"))],
            contacts: [Fixture.contact(of: 210)],
            answer: .noProvider
        ),
        .init(
            name: "an interpreter in the bundle, in the app's own terminal",
            program: .chat,
            below: [Fixture.process(210, .shell), Fixture.process(211, .inChat("node"), parent: 210)],
            contacts: [Fixture.contact(of: 211)],
            answer: .noProvider
        ),
        .init(
            name: "a shell in the bundle",
            program: .chat,
            below: Fixture.tools() + [Fixture.process(210, .inChat("bash"))],
            contacts: [Fixture.contact(of: 210)],
            answer: .noProvider
        ),
        .init(
            name: "a helper that an interpreter in the bundle started",
            program: .chat,
            below: Fixture.tools() + [
                Fixture.process(210, .inChat("node")),
                Fixture.process(211, .chatHelper("Example Network"), parent: 210),
            ],
            contacts: [Fixture.contact(of: 211)],
            answer: .proposed
        ),
        .init(
            name: "a helper that has ended",
            program: .chat,
            below: Fixture.tools() + [Fixture.process(210, .chatHelper("Example Network"), endedAt: 2)],
            contacts: [Fixture.contact(of: 210)],
            answer: .proposed
        ),
        .init(
            name: "one whose last sighting was given as before its first",
            contacts: [Fixture.contact(from: 10, to: 0)],
            since: 5,
            answer: .proposed
        ),
    ]

    @Test(arguments: contacts)
    func `a helper's contact is the app's, and an interpreter's never is`(_ row: PossibleAgentEvidenceTests.Row) {
        Evidence.check(row)
    }

    static let tools: [PossibleAgentEvidenceTests.Row] = [
        .init(
            name: "three programs that have ended",
            below: [
                Fixture.process(201, .git, at: 1, endedAt: 1), Fixture.process(202, .search, at: 2, endedAt: 3),
                Fixture.process(203, .build, at: 3, endedAt: 4),
            ],
            answer: .proposed
        ),
        .init(
            name: "a shell that a helper started before both ended",
            program: .chat,
            below: [
                Fixture.process(200, .chatHelper("Example One"), endedAt: 6),
                Fixture.process(201, .shell, parent: 200, at: 4, endedAt: 5),
            ],
            answer: .proposed
        ),
        .init(
            name: "three interpreters and a shell in the bundle",
            program: .chat,
            below: ["node", "python3", "ruby", "bash"].enumerated().map { index, name in
                Fixture.process(201 + Int32(index), .inChat(name))
            },
            answer: .tooFewTools
        ),
        .init(
            name: "a shell that an interpreter in the bundle started",
            program: .chat,
            below: [Fixture.process(200, .inChat("node")), Fixture.process(201, .shell, parent: 200)],
            answer: .tooFewTools
        ),
        .init(
            name: "for an interpreter in the bundle, three others of the bundle",
            program: .inChat("node"),
            below: [
                Fixture.process(201, .chat), Fixture.process(202, .chatHelper("Example One")),
                Fixture.process(203, .inChat("example-tool")),
            ],
            answer: .proposed
        ),
        .init(
            name: "a third whose path is the program's own in another Unicode form",
            program: .helper.at("/opt/caf\u{E9}/run"),
            below: [
                Fixture.process(201, .git), Fixture.process(202, .search),
                Fixture.process(203, .helper.at("/opt/cafe\u{301}/run")),
            ],
            answer: .proposed
        ),
    ]

    @Test(arguments: tools)
    func `a program in the app's bundle is no tool of the app's, and one that has ended is`(
        _ row: PossibleAgentEvidenceTests.Row
    ) {
        Evidence.check(row)
    }

    @Test func `an interpreter in an app's bundle is proposed by its own path, never as the app`() {
        let activity = Fixture.activity(.inChat("node"), below: [Fixture.process(201, .shell)])
        let proposal = Fixture.proposal(activity)
        #expect(proposal?.program == .program(
            path: ObservedString("/Applications/Example Chat.app/Contents/Resources/bin/node")
        ))
        #expect(proposal?.knownBy == .sharedInterpreter)
    }

    @Test func `a contact is never last seen before it was first seen`() {
        let contact = Fixture.contact(from: 10, to: 0)
        #expect(contact.firstSeen == SessionFixture.at(10))
        #expect(contact.lastSeen == contact.firstSeen)
    }
}
