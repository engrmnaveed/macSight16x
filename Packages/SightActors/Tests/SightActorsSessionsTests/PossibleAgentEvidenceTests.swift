// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

// What counts as evidence of a possible agent, and when (docs/engineering/actors-and-agents.md §5): whose contact,
// which programs are tools, and how close together they must be. Times are seconds after `SessionFixture.start`.

private typealias Fixture = PossibleAgentFixture

@Suite("The evidence of a possible agent")
struct PossibleAgentEvidenceTests {
    enum Answer: Sendable {
        case proposed, noProvider, tooFewTools
    }

    /// A case: what the candidate runs, what was seen below it and which contacts, and the answer.
    struct Row: CustomTestStringConvertible, Sendable {
        let name: String
        var program = EngineProgram.helper
        var below = PossibleAgentFixture.tools()
        var contacts = [PossibleAgentFixture.contact()]
        var since: Double = 0
        let answer: Answer

        var testDescription: String {
            name
        }
    }

    static func check(_ row: Row) {
        let finding = PossibleAgentRule.finding(
            for: Fixture.activity(row.program, below: row.below, contacts: row.contacts, since: row.since)
        )
        switch (row.answer, finding) {
        case (.proposed, .possibleAgent), (.noProvider, .notProposed(.noProviderSeen)),
             (.tooFewTools, .notProposed(.tooFewToolsSeen)):
            break
        default:
            Issue.record("\(row.name): \(finding)")
        }
    }

    // MARK: Whose contact

    static let contacts: [Row] = [
        Row(name: "its own, by address", contacts: [Fixture.contact(Fixture.provider, .address)], answer: .proposed),
        Row(name: "none", contacts: [], answer: .noProvider),
        Row(
            name: "a tool's: the tool's own",
            below: Fixture.tools() + [Fixture.process(210, .curl)],
            contacts: [Fixture.contact(of: 210)],
            answer: .noProvider
        ),
        Row(
            name: "a process below a tool",
            below: Fixture.tools() + [Fixture.process(211, .helper, parent: 201)],
            contacts: [Fixture.contact(of: 211)],
            answer: .noProvider
        ),
        Row(name: "a process nobody listed", contacts: [Fixture.contact(of: 999)], answer: .noProvider),
        Row(
            name: "an app's helper: the app's",
            program: .chat,
            below: Fixture.tools() + [Fixture.process(210, .chatHelper("Example Network"))],
            contacts: [Fixture.contact(of: 210)],
            answer: .proposed
        ),
        Row(
            name: "an app's helper below another helper",
            program: .chat,
            below: Fixture.tools() + [
                Fixture.process(210, .chatHelper("Example One")),
                Fixture.process(211, .chatHelper("Example Two"), parent: 210),
            ],
            contacts: [Fixture.contact(of: 211)],
            answer: .proposed
        ),
        Row(
            name: "another copy of a program with no bundle",
            below: Fixture.tools() + [Fixture.process(210, .helper)],
            contacts: [Fixture.contact(of: 210)],
            answer: .noProvider
        ),
        Row(
            name: "another script of one interpreter in one bundle",
            program: .python,
            below: Fixture.tools() + [Fixture.process(210, .python)],
            contacts: [Fixture.contact(of: 210)],
            answer: .noProvider
        ),
        Row(
            name: "ended before the program it runs now",
            contacts: [Fixture.contact(from: 0, to: 4)],
            since: 5,
            answer: .noProvider
        ),
        Row(
            name: "still open when it began the program it runs now",
            contacts: [Fixture.contact(from: 0, to: 5)],
            since: 5,
            answer: .proposed
        ),
    ]

    @Test(arguments: contacts)
    func `only a contact of the program's own processes counts`(_ row: Row) {
        Self.check(row)
    }

    // MARK: Which programs are tools

    static let tools: [Row] = [
        Row(name: "none", below: [], answer: .tooFewTools),
        Row(name: "two programs", below: Array(Fixture.tools().prefix(2)), answer: .tooFewTools),
        Row(name: "one shell", below: [Fixture.process(201, .shell)], answer: .proposed),
        Row(
            name: "one interpreter and one launcher",
            below: [
                Fixture.process(201, .node),
                Fixture.process(202, .platform("/usr/bin/env")),
            ],
            answer: .tooFewTools
        ),
        Row(
            name: "one program three times",
            below: [
                Fixture.process(201, .git, at: 1), Fixture.process(202, .git, at: 2),
                Fixture.process(203, .git, at: 3),
            ],
            answer: .tooFewTools
        ),
        Row(
            name: "one name in three folders",
            below: ["/opt/a/git", "/opt/b/git", "/opt/c/git"].enumerated().map { index, path in
                Fixture.process(201 + Int32(index), .platform(path))
            },
            answer: .proposed
        ),
        Row(
            name: "two of three with no known path",
            below: [
                Fixture.process(201, .git), Fixture.process(202, .unreadable), Fixture.process(203, .unreadable),
            ],
            answer: .tooFewTools
        ),
        Row(
            name: "a third whose path was cut",
            below: [
                Fixture.process(201, .git), Fixture.process(202, .search),
                Fixture.process(203, .platform("/opt/" + String(repeating: "a", count: ObservedString.byteLimit))),
            ],
            answer: .tooFewTools
        ),
        Row(
            name: "a third another program started",
            below: [
                Fixture.process(201, .git), Fixture.process(202, .search), Fixture.process(203, .build, parent: 201),
            ],
            answer: .tooFewTools
        ),
        Row(
            name: "a shell a tool started",
            below: [Fixture.process(201, .git), Fixture.process(202, .shell, parent: 201)],
            answer: .tooFewTools
        ),
        Row(
            name: "a third whose parent is not known",
            below: [
                Fixture.process(201, .git), Fixture.process(202, .search), Fixture.process(203, .build, parent: nil),
            ],
            answer: .tooFewTools
        ),
        Row(
            name: "a third that is the program itself again",
            below: [Fixture.process(201, .git), Fixture.process(202, .search), Fixture.process(203, .helper)],
            answer: .tooFewTools
        ),
        Row(
            name: "an interpreter's third that is the interpreter again",
            program: .node,
            below: [Fixture.process(201, .git), Fixture.process(202, .search), Fixture.process(203, .node)],
            answer: .tooFewTools
        ),
        Row(
            name: "three of an app's own helpers",
            program: .chat,
            below: [
                Fixture.process(201, .chatHelper("Example One")), Fixture.process(202, .chatHelper("Example Two")),
                Fixture.process(203, .chatHelper("Example Three")),
            ],
            answer: .tooFewTools
        ),
        Row(
            name: "three programs an app's helper started",
            program: .chat,
            below: [Fixture.process(200, .chatHelper("Example One"))] + [
                Fixture.process(201, .git, parent: 200), Fixture.process(202, .search, parent: 200),
                Fixture.process(203, .build, parent: 200),
            ],
            answer: .proposed
        ),
        Row(
            name: "a third first seen before the program it runs now",
            below: Fixture.tools(4, 5, 6),
            contacts: [Fixture.contact(from: 0, to: 6)],
            since: 5,
            answer: .tooFewTools
        ),
    ]

    @Test(arguments: tools)
    func `only other programs the candidate itself started are tools`(_ row: Row) {
        Self.check(row)
    }
}

// MARK: How close together

extension PossibleAgentEvidenceTests {
    static func shell(at second: Double) -> [ObservedProcess] {
        [Fixture.process(201, .shell, at: second)]
    }

    static let times: [Row] = [
        Row(name: "a shell 599 s after", below: shell(at: 599), answer: .proposed),
        Row(name: "a shell 600 s after", below: shell(at: 600), answer: .proposed),
        Row(name: "a shell 601 s after", below: shell(at: 601), answer: .tooFewTools),
        Row(
            name: "a shell 600 s before",
            below: shell(at: 0),
            contacts: [Fixture.contact(from: 600)],
            answer: .proposed
        ),
        Row(
            name: "a shell 601 s before",
            below: shell(at: 0),
            contacts: [Fixture.contact(from: 601)],
            answer: .tooFewTools
        ),
        Row(
            name: "a shell an hour into a connection held open",
            below: shell(at: 3600),
            contacts: [Fixture.contact(from: 0, to: 7200)],
            answer: .proposed
        ),
        Row(name: "three programs up to 600 s after", below: Fixture.tools(100, 300, 600), answer: .proposed),
        Row(name: "three programs up to 601 s after", below: Fixture.tools(100, 300, 601), answer: .tooFewTools),
        Row(
            name: "three programs across 600 s, the contact between them",
            below: Fixture.tools(0, 300, 600),
            contacts: [Fixture.contact(from: 200)],
            answer: .proposed
        ),
        Row(
            name: "three programs across 601 s, the contact between them",
            below: Fixture.tools(0, 300, 601),
            contacts: [Fixture.contact(from: 200)],
            answer: .tooFewTools
        ),
        Row(
            name: "three programs across 601 s of a connection held open",
            below: Fixture.tools(0, 300, 601),
            contacts: [Fixture.contact(from: 0, to: 7200)],
            answer: .tooFewTools
        ),
        Row(
            name: "three programs close together, 601 s from the only contact",
            below: Fixture.tools(599, 600, 601),
            answer: .tooFewTools
        ),
        Row(
            name: "a later three, after one that came too early",
            below: Fixture.tools(0, 1000, 1010) + [Fixture.process(204, .git, at: 1020)],
            contacts: [Fixture.contact(from: 1500)],
            answer: .proposed
        ),
        Row(
            name: "the second of two contacts",
            below: Fixture.tools(5000, 5001, 5002),
            contacts: [Fixture.contact(from: 0), Fixture.contact(from: 5300)],
            answer: .proposed
        ),
    ]

    @Test(arguments: times)
    func `the contact and the tools lie within ten minutes, exactly ten included`(_ row: Row) {
        Self.check(row)
    }
}

// MARK: What a proposal lists

extension PossibleAgentEvidenceTests {
    @Test func `each provider is listed once, in the order of its first contact, with what that rests on`() {
        let other = ModelProviderKey(rawValue: "other-model-service")
        let contacts = [
            Fixture.contact(Fixture.provider, .address, from: 9),
            Fixture.contact(other, .address, from: 5),
            Fixture.contact(Fixture.provider, .boundName, from: 7),
            Fixture.contact(of: 201, ModelProviderKey(rawValue: "a-tools-own"), from: 1),
        ]
        let proposal = Fixture.proposal(Fixture.activity(contacts: contacts))
        #expect(proposal?.providers == [
            .init(key: other, basis: .address), .init(key: Fixture.provider, basis: .boundName),
        ])
    }

    @Test func `each tool is listed once, in the order it was first seen, a shell marked as one`() {
        let below = [
            Fixture.process(205, .git, at: 40), Fixture.process(204, .shell, at: 15),
            Fixture.process(203, .node, at: 30), Fixture.process(202, .git, at: 10),
        ]
        let proposal = Fixture.proposal(Fixture.activity(below: below))
        #expect(proposal?.tools.map(\.path.untrusted) == [
            "/opt/example/bin/git", "/bin/zsh", "/opt/example/bin/node",
        ])
        #expect(proposal?.tools.map(\.runner) == [nil, .shell, .interpreter])
    }

    @Test(arguments: [32, 33, 100])
    func `at most 32 tools are listed, and the rest are counted`(_ count: Int) {
        let below = (0 ..< count).map { index in
            Fixture.process(300 + Int32(index), .platform("/opt/example/bin/tool-\(index)"), at: Double(index))
        }
        let proposal = Fixture.proposal(Fixture.activity(below: below))
        #expect(proposal?.tools.map(\.path.untrusted) == (0 ..< 32).map { "/opt/example/bin/tool-\($0)" })
        #expect(proposal?.toolsLeftOut == count - 32)
    }

    @Test func `two paths that differ only in their Unicode form are two programs`() {
        let below = [
            Fixture.process(201, .platform("/opt/caf\u{E9}/run")),
            Fixture.process(202, .platform("/opt/cafe\u{301}/run")),
            Fixture.process(203, .git),
        ]
        #expect(Fixture.proposal(Fixture.activity(below: below))?.tools.count == 3)
    }
}
