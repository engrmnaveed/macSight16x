// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
@testable import SightExplain
import Testing

/// From a connection to the rule for possible agents, and from what the rule proposes to the words
/// (docs/engineering/actors-and-agents.md §5): which destinations count as a contact with a model provider, and what a
/// proposal's evidence holds. Every proposal here is the rule's own.
struct PossibleAgentProposalTests {
    static let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    static let candidate = key(100)

    static func key(_ pid: Int32) -> ProcessKey {
        ProcessKey(pid: pid, startMicroseconds: 1_795_000_000_000_000 + Int64(pid) * 1000)
    }

    static func process(_ pid: Int32, _ path: String, parent: Int32, team: String? = "EXAMPLETM9") -> ObservedProcess {
        ObservedProcess(
            key: key(pid),
            source: .demo,
            parent: .known(key(parent)),
            ownerUserID: .known(501),
            executablePath: .known(ObservedString(path)),
            name: .unknown(.notReported),
            signing: .known(SigningIdentity(
                signingIdentifier: ObservedString("com.example.program"),
                teamIdentifier: team.map(ObservedString.init),
                isPlatformBinary: false,
                isAdHoc: team == nil,
                validity: team == nil ? .validWithoutAppleAnchor : .anchoredToApple
            )),
            workingDirectory: .unknown(.notReported),
            responsible: .unknown(.notReported),
            firstSeen: start,
            lastSeen: start,
            exit: nil
        )
    }

    /// The session engine's own answer for a program started in a terminal: no session, and an app that is not the
    /// program, which is the terminal unless the program is in another app's bundle.
    static func attribution(of program: ObservedProcess) throws -> SessionAttribution {
        var engine = try SessionEngine(
            recognizer: AgentMatcher.empty,
            began: start,
            home: #require(ProjectRule(home: "/Users/example")),
            startsAreExact: false
        )
        let terminal = process(50, "/Applications/Example Terminal.app/Contents/MacOS/Example Terminal", parent: 1)
        engine.apply(.appeared(terminal))
        engine.apply(.appeared(program))
        engine.apply(.resynchronized)
        engine.settle()
        let answer = try #require(engine.answer(for: program.key))
        guard case .app = answer.attribution.actor else {
            Issue.record("the engine names \(answer.attribution.actor)")
            return .notYetResolved
        }
        return .answered(answer)
    }

    /// What the rule says of a program that started these programs and made these connections.
    static func finding(
        _ path: String = "/opt/example/bin/aider",
        team: String? = "EXAMPLETM9",
        ran tools: [String] = ["/opt/example/bin/git", "/opt/example/bin/pytest", "/bin/zsh"],
        reached destinations: [Destination]
    ) throws -> PossibleAgentFinding {
        let program = process(100, path, parent: 50, team: team)
        let activity = try ProgramActivity(
            candidate: program,
            below: tools.enumerated().map { process(200 + Int32($0.offset), $0.element, parent: 100) },
            inAgentsSessions: .known([]),
            attribution: attribution(of: program),
            runsProgramSince: start,
            isAnotherPersons: .known(false),
            browser: .known(.notABrowser),
            isInRegistry: .known(false),
            personsAnswer: .known(nil),
            contacts: .known(destinations.compactMap {
                ModelProviderContact(by: candidate, to: $0, firstSeen: start, lastSeen: start)
            })
        )
        return PossibleAgentRule.finding(for: activity)
    }

    static func proposal(_ finding: PossibleAgentFinding) throws -> PossibleAgentProposal {
        guard case let .possibleAgent(proposal) = finding else {
            throw NotProposed()
        }
        return proposal
    }

    struct NotProposed: Error {}

    // MARK: Which destinations are contacts

    @Test func `a model provider recognized by a name tied to the address is a contact, by that name`() throws {
        let contact = try #require(try ModelProviderContact(
            by: Self.candidate, to: Agents.anthropic(), firstSeen: Self.start, lastSeen: Self.start + 5
        ))
        #expect(contact.process == Self.candidate)
        #expect(contact.provider == ModelProviderKey(rawValue: "anthropic"))
        #expect(contact.basis == .boundName)
        #expect(contact.firstSeen == Self.start && contact.lastSeen == Self.start + 5)
    }

    @Test func `one recognized by the address alone is a contact, by the address`() throws {
        let provider = try DestinationTests.service("anthropic", "Anthropic", host: nil, category: "model-providers")
        let contact = try #require(ModelProviderContact(
            by: Self.candidate, to: provider, firstSeen: Self.start, lastSeen: Self.start
        ))
        #expect(contact.basis == .address)
    }

    /// A claimed name, a shared domain (which reads as its host), an address, this Mac, every other category, and a
    /// browser's destination, which is not kept.
    @Test func `nothing else is a contact, whatever name the program claimed`() throws {
        let others: [Destination] = try [
            Agents.claimedProvider(),
            Places.host("api.model.example"),
            Places.host("api.model.example", claim: "api.anthropic.com"),
            Places.address(.ipv4(192, 0, 2, 7)),
            Places.thisMac(11434),
            Destinations.github(),
            DestinationTests.service("x", "X", host: "x.example", category: "analytics"),
            DestinationTests.service("x", "X", host: nil, category: "model-providers-2"),
            .notKept,
        ]
        for destination in others {
            let contact = ModelProviderContact(
                by: Self.candidate, to: destination, firstSeen: Self.start, lastSeen: Self.start
            )
            #expect(contact == nil)
        }
        #expect(try Self.finding(reached: others) == .notProposed(.noProviderSeen))
    }

    // MARK: From a proposal to its evidence

    static func evidence(
        _ finding: PossibleAgentFinding,
        name: String = "aider",
        running: Observed<Bool> = .known(true),
        provider: Destination
    ) throws -> PossibleAgentEvidence {
        try PossibleAgentEvidence(
            of: proposal(finding),
            program: Agents.possible(name),
            running: running,
            provider: provider
        )
    }

    static func lines(_ evidence: PossibleAgentEvidence) -> [String] {
        Sentence.classifyEvidence(evidence, context: AgentsWords.context).map(\.text)
    }

    @Test func `a proposal reads as C5 draws it, its tools by their files' names`() throws {
        let provider = try Agents.anthropic()
        let evidence = try Self.evidence(Self.finding(reached: [provider]), provider: provider)
        #expect(evidence.tools == ["zsh", "git", "pytest"].map(ObservedString.init))
        #expect(evidence.moreTools == 0)
        #expect(evidence.knownBy == .signature)
        #expect(Self.lines(evidence) == [
            "It talks to a model provider (Anthropic).", "It runs other tools: zsh, git, pytest.",
        ])
    }

    @Test func `a program not known to run, or known to have ended, is worded in the past`() throws {
        let provider = try Agents.anthropic()
        for running in [Observed<Bool>.unknown(.notReported), .known(false)] {
            let evidence = try Self.evidence(Self.finding(reached: [provider]), running: running, provider: provider)
            #expect(evidence.running == running)
            #expect(Self.lines(evidence) == [
                "It talked to a model provider (Anthropic).", "It ran other tools: zsh, git, pytest.",
            ])
        }
    }

    @Test func `programs of one file name are named once and still counted`() throws {
        let provider = try Agents.anthropic()
        let tools = ["/opt/a/git", "/opt/b/git", "/opt/c/git"]
        let evidence = try Self.evidence(Self.finding(ran: tools, reached: [provider]), provider: provider)
        #expect(evidence.tools == [ObservedString("git")])
        #expect(evidence.moreTools == 2)
        #expect(Self.lines(evidence).last == "It runs other tools: git and 2 more.")
        #expect(Sentence.possibleAgentCaption(evidence).text == "Talks to a model provider and runs other tools.")
    }

    @Test func `the programs a proposal only counts are counted in the words`() throws {
        let provider = try Agents.anthropic()
        let tools = (0 ..< 40).map { "/opt/example/bin/tool-\($0)" }
        let evidence = try Self.evidence(Self.finding(ran: tools, reached: [provider]), provider: provider)
        #expect(evidence.tools.count == PossibleAgentRule.toolsKept)
        #expect(evidence.moreTools == 40 - PossibleAgentRule.toolsKept)
        #expect(Self.lines(evidence).last == "It runs other tools: tool-0, tool-1, tool-10, and 37 more.")
    }

    @Test func `a program whose path ends in no file's name is counted, not named`() throws {
        let provider = try Agents.anthropic()
        let all = try Self.evidence(
            Self.finding(ran: ["/opt/a/", "/opt/b/", "/opt/c/"], reached: [provider]), provider: provider
        )
        #expect(all.tools.isEmpty && all.moreTools == 3)
        #expect(Self.lines(all).last == "It runs other tools.")
    }

    @Test func `a file's name is what follows the last slash byte`() throws {
        let provider = try Agents.anthropic()
        // A combining mark straight after a slash joins it into one character, and is still part of the name.
        let evidence = try Self.evidence(
            Self.finding(ran: ["/opt/bin/\u{301}x/sh", "/opt/bin/\u{301}tool"], reached: [provider]), provider: provider
        )
        #expect(evidence.tools == [ObservedString("\u{301}tool"), ObservedString("sh")])
    }

    @Test func `the provider named is one the proposal lists`() throws {
        let provider = try Agents.anthropic()
        let other = try DestinationTests.service("other", "Other", host: nil, category: "model-providers")
        let finding = try Self.finding(reached: [provider])
        #expect(throws: AgentsInputRefusal.providerNotProposed) { try Self.evidence(finding, provider: other) }
        #expect(throws: AgentsInputRefusal.notAModelProvider) {
            try Self.evidence(finding, provider: Agents.claimedProvider())
        }
        #expect(throws: AgentsInputRefusal.notAModelProvider) {
            try Self.evidence(finding, provider: Destinations.github())
        }
        let both = try Self.finding(reached: [other, provider])
        #expect(try Self.lines(Self.evidence(both, provider: provider)).first
            == "It talks to a model provider (Anthropic).")
    }

    // MARK: What the program could be known by

    @Test func `an interpreter's evidence, and an unsigned program's, say what they could be known by`() throws {
        let provider = try Agents.anthropic()
        let shared = try Self.finding("/opt/example/bin/python3", reached: [provider])
        #expect(try Self.evidence(shared, name: "python3", provider: provider).knownBy == .sharedInterpreter)
        let unsigned = try Self.finding(team: nil, reached: [provider])
        #expect(try Self.evidence(unsigned, provider: provider).knownBy == .noTrustedSignature)
    }

    @Test func `an interpreter an app ships gets two answers of its own, and the app is never asked about`() throws {
        let provider = try Agents.anthropic()
        let path = "/Applications/Example Editor.app/Contents/Resources/bin/node"
        let finding = try Self.finding(path, reached: [provider])
        #expect(try Self.proposal(finding).program == .program(path: ObservedString(path)))
        let evidence = try Self.evidence(finding, name: "node", provider: provider)
        #expect(PossibleAgentAnswer.offered(for: evidence.knownBy) == [.justAnApp, .askMeLater])
        #expect(Sentence.classifyLimit(evidence, context: AgentsWords.context)?.text
            == "Sight can't tell apart the programs that node runs, so it can't call one of them an agent.")
    }
}
