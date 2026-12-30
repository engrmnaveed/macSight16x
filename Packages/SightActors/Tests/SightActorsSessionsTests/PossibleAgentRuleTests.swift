// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

// When a program the registry does not know is proposed as a possible agent (docs/engineering/actors-and-agents.md §5).
// Each test starts from a case the rule proposes (`PossibleAgentFixture`) and changes one thing.

private typealias Fixture = PossibleAgentFixture

@Suite("When a program is a possible agent")
struct PossibleAgentRuleTests {
    /// One change to the proposed case, and the answer it gives.
    struct Row: CustomTestStringConvertible, Sendable {
        let name: String
        let expected: PossibleAgentFinding
        let change: @Sendable (inout ProgramActivity) -> Void

        var testDescription: String {
            name
        }
    }

    @Test func `the thresholds are ten minutes, three different programs or one shell, and 32 tools named`() {
        #expect(PossibleAgentRule.window == 600)
        #expect(PossibleAgentRule.distinctTools == 3)
        #expect(PossibleAgentRule.distinctShells == 1)
        #expect(PossibleAgentRule.toolsKept == 32)
    }

    @Test func `a program that reaches a model provider and starts three programs is proposed, and on what`() {
        let proposal = Fixture.proposal(Fixture.activity())
        #expect(proposal?.process == SessionFixture.key(100))
        #expect(proposal?.program == .program(path: ObservedString("/opt/example/bin/example-helper")))
        #expect(proposal?.knownBy == .signature)
        #expect(proposal?.providers == [.init(key: Fixture.provider, basis: .boundName)])
        #expect(proposal?.tools.map(\.path.untrusted) == [
            "/opt/example/bin/git", "/opt/example/bin/example-search", "/opt/example/bin/example-build",
        ])
        #expect(proposal?.tools.allSatisfy { $0.runner == nil } == true)
        #expect(proposal?.toolsLeftOut == 0)
    }

    // MARK: Never proposed

    static let session = AttributedActor.session(SessionFixture.root(pid: 90))

    static let exclusions: [Row] = [
        Row(name: "another person's login", expected: .notProposed(.anotherPersons)) {
            $0.isAnotherPersons = .known(true)
        },
        Row(name: "a browser listed by its signature", expected: .notProposed(.browser)) {
            $0.browser = .known(.listedBySignature)
        },
        Row(name: "a program in the default browser or in an added app", expected: .notProposed(.browser)) {
            $0.browser = .known(.inListedApp)
        },
        Row(name: "part of macOS", expected: .notProposed(.partOfMacOS)) {
            $0.candidate.signing = EngineProgram.shell.signing
        },
        Row(name: "in a recognized agent's session", expected: .notProposed(.inASession)) {
            $0.attribution = Fixture.answer(session)
        },
        Row(name: "said to be an agent", expected: .notProposed(.answered)) { $0.personsAnswer = .known(.agent) },
        Row(name: "said to be a bot", expected: .notProposed(.answered)) { $0.personsAnswer = .known(.bot) },
        Row(name: "said to be just an app", expected: .notProposed(.answered)) { $0.personsAnswer = .known(.app) },
        Row(name: "in the registry", expected: .notProposed(.inTheRegistry)) { $0.isInRegistry = .known(true) },
    ]

    @Test(arguments: exclusions)
    func `what the rule never judges is not proposed, whatever it did`(_ row: Row) {
        var activity = Fixture.activity()
        row.change(&activity)
        #expect(PossibleAgentRule.finding(for: activity) == row.expected)
    }

    @Test(arguments: exclusions)
    func `and says so even when nothing else is known of it`(_ row: Row) {
        var activity = Fixture.activity()
        for missing in Self.missing {
            missing.change(&activity)
        }
        row.change(&activity)
        #expect(PossibleAgentRule.finding(for: activity) == row.expected)
    }

    /// A program that says it is part of macOS, with a signature checked this far, and what the rule makes of it.
    struct Claim: CustomTestStringConvertible, Sendable {
        let name: String
        let validity: SignatureValidity
        let isAdHoc: Bool
        let expected: PossibleAgentReference.Answer

        var testDescription: String {
            name
        }
    }

    static let claims = [
        Claim(name: "Apple's", validity: .anchoredToApple, isAdHoc: false, expected: .notProposed(.partOfMacOS)),
        Claim(name: "ad hoc", validity: .validWithoutAppleAnchor, isAdHoc: true, expected: .proposed),
        Claim(name: "no Apple anchor", validity: .validWithoutAppleAnchor, isAdHoc: false, expected: .proposed),
        Claim(name: "not valid", validity: .invalid, isAdHoc: false, expected: .proposed),
        Claim(name: "not checked", validity: .notChecked, isAdHoc: false, expected: .notKnown(.signer)),
    ]

    @Test(arguments: claims)
    func `a program is part of macOS only by a signature that verifies, never because it says so`(_ claim: Claim) {
        let program = EngineProgram.helper.with {
            $0.teamIdentifier = nil
            $0.isPlatformBinary = true
            $0.isAdHoc = claim.isAdHoc
            $0.validity = claim.validity
        }
        let finding = PossibleAgentRule.finding(for: Fixture.activity(program))
        #expect(PossibleAgentReference.Answer(finding) == claim.expected)
        if case let .possibleAgent(proposal) = finding {
            #expect(proposal.knownBy == .noTrustedSignature)
        }
    }

    /// A chat page open in a browser and one helper script: what would make any other app a possible agent.
    @Test(arguments: BrowserStanding.allCases)
    func `an app on the list of browsers is never proposed, whatever put it there, and any other app is`(
        _ standing: BrowserStanding
    ) {
        var activity = Fixture.activity(.chat, below: [Fixture.process(201, .shell)])
        activity.browser = .known(standing)
        let app = AttributedActor.app(bundlePath: ObservedString("/Applications/Example Chat.app"))
        guard standing != .notABrowser else {
            #expect(Fixture.proposal(activity)?.program == app)
            return
        }
        #expect(PossibleAgentRule.finding(for: activity) == .notProposed(.browser))
        // What it reached is never needed, so nobody has to gather it.
        activity.contacts = .unknown(.notReported)
        #expect(PossibleAgentRule.finding(for: activity) == .notProposed(.browser))
    }

    // MARK: Facts not known

    static let missing: [Row] = [
        Row(name: "whose login", expected: .notKnown(.person)) { $0.isAnotherPersons = .unknown(.notReported) },
        Row(name: "whether a browser", expected: .notKnown(.browser)) { $0.browser = .unknown(.notReported) },
        Row(name: "who signed it", expected: .notKnown(.signer)) { $0.candidate.signing = .unknown(.notReported) },
        Row(name: "no answer yet", expected: .notKnown(.session)) { $0.attribution = .notYetResolved },
        Row(name: "whether an agent runs its programs", expected: .notKnown(.session)) {
            $0.inAgentsSessions = .unknown(.notReported)
        },
        Row(name: "no registry", expected: .notKnown(.registry)) { $0.isInRegistry = .unknown(.notReported) },
        Row(name: "what the person said", expected: .notKnown(.answers)) {
            $0.personsAnswer = .unknown(.notReported)
        },
        Row(name: "which program", expected: .notKnown(.program)) {
            $0.candidate.executablePath = .unknown(.notReported)
        },
        Row(name: "names not covered", expected: .notKnown(.modelProviders)) { $0.contacts = .unknown(.notCovered) },
    ]

    /// Other ways one of those facts can be missing.
    static let alsoMissing: [Row] = [
        Row(name: "never seen", expected: .notKnown(.session)) { $0.attribution = .notYetSeen },
        Row(name: "may have lost its session", expected: .notKnown(.session)) {
            $0.attribution = Fixture.answer(mayHaveLostSession: true)
        },
        Row(name: "a walk cut short", expected: .notKnown(.session)) {
            $0.attribution = Fixture.answer(walkEnd: .parentGone)
        },
        Row(name: "another process's answer", expected: .notKnown(.session)) {
            $0.attribution = Fixture.answer(of: 101)
        },
        Row(name: "another process's session", expected: .notKnown(.session)) {
            $0.attribution = Fixture.answer(of: 101, session)
        },
        Row(name: "a cut path", expected: .notKnown(.program)) {
            $0.candidate.executablePath = .known(
                ObservedString("/opt/" + String(repeating: "a", count: ObservedString.byteLimit))
            )
        },
        Row(name: "names not reported", expected: .notKnown(.modelProviders)) {
            $0.contacts = .unknown(.notReported)
        },
    ]

    @Test(arguments: missing + alsoMissing)
    func `a fact the rule needs and does not have is said, and nothing is proposed`(_ row: Row) {
        var activity = Fixture.activity()
        row.change(&activity)
        #expect(PossibleAgentRule.finding(for: activity) == row.expected)
    }

    static let cutShort: [WalkEnd] = [
        .parentUnknown(.notReported), .parentGone, .parentNotOlder, .depthLimit, .depthLimitAnchored, .notInTable,
    ]

    @Test(arguments: cutShort)
    func `a walk cut short never proposes, whoever its answer names`(_ end: WalkEnd) {
        let path = ObservedString("/opt/example/bin/example-helper")
        let actors: [AttributedActor] = [
            .app(bundlePath: ObservedString("/Applications/Example Terminal.app")), .program(path: path), .system,
            .notKnown(.notReported),
        ]
        for actor in actors {
            var activity = Fixture.activity()
            activity.attribution = Fixture.answer(actor, walkEnd: end)
            #expect(PossibleAgentRule.finding(for: activity) == .notKnown(.session), "\(actor)")
        }
    }

    @Test func `with names not covered, a program that did nothing reads not known, never no provider seen`() {
        var activity = Fixture.activity(below: [], contacts: [])
        activity.contacts = .unknown(.notCovered)
        #expect(PossibleAgentRule.finding(for: activity) == .notKnown(.modelProviders))
    }

    // MARK: Known by

    /// One program, and what a proposal says it could be known by.
    struct Identity: CustomTestStringConvertible, Sendable {
        let name: String
        let program: EngineProgram
        let expected: PossibleAgentProposal.KnownBy

        init(_ name: String, _ program: EngineProgram, _ expected: PossibleAgentProposal.KnownBy) {
            self.name = name
            self.program = program
            self.expected = expected
        }

        var testDescription: String {
            name
        }
    }

    private static let cut = ObservedString(String(repeating: "a", count: ObservedString.byteLimit + 1))

    static let identities = [
        Identity("signed by a team", .helper, .signature),
        Identity("a chat app", .chat, .signature),
        Identity("ad hoc", .helper.with { $0.isAdHoc = true }, .noTrustedSignature),
        Identity("no team", .helper.with { $0.teamIdentifier = nil }, .noTrustedSignature),
        Identity("an empty team", .helper.with { $0.teamIdentifier = ObservedString("") }, .noTrustedSignature),
        Identity("a cut team", .helper.with { $0.teamIdentifier = cut }, .noTrustedSignature),
        Identity("no identifier", .helper.with { $0.signingIdentifier = ObservedString("") }, .noTrustedSignature),
        Identity("a cut identifier", .helper.with { $0.signingIdentifier = cut }, .noTrustedSignature),
        Identity("nobody signed it", .helper.with { $0 = .ofNobody }, .noTrustedSignature),
        // The registry could not list these either: an answer is kept by what a rule of its own could name.
        Identity(
            "an identifier with a space",
            .helper.with { $0.signingIdentifier = ObservedString("com.example helper") },
            .noTrustedSignature
        ),
        Identity(
            "an identifier longer than the registry reads",
            .helper.with { $0.signingIdentifier = ObservedString(String(repeating: "a", count: 257)) },
            .noTrustedSignature
        ),
        Identity(
            "a team in small letters",
            .helper.with { $0.teamIdentifier = ObservedString("exampletm9") },
            .noTrustedSignature
        ),
        Identity("no Apple anchor", .helper.with { $0.validity = .validWithoutAppleAnchor }, .noTrustedSignature),
        Identity("not checked", .helper.with { $0.validity = .notChecked }, .noTrustedSignature),
        Identity("not valid", .helper.with { $0.validity = .invalid }, .noTrustedSignature),
        Identity("an interpreter, whoever signed it", .node, .sharedInterpreter),
        Identity("an interpreter in a bundle of its own", .python, .sharedInterpreter),
        Identity("an interpreter in an app's bundle", .inChat("node"), .sharedInterpreter),
        Identity("an interpreter signed by nobody", .python.with { $0.validity = .invalid }, .sharedInterpreter),
        Identity("node, renamed", .helper.with { $0.signingIdentifier = ObservedString("node") }, .sharedInterpreter),
    ]

    @Test(arguments: identities)
    func `a proposal says what the program could be known by, with the signature where that is it`(
        _ identity: Identity
    ) throws {
        let activity = Fixture.activity(identity.program)
        let proposal = try #require(Fixture.proposal(activity))
        #expect(proposal.knownBy == identity.expected)
        #expect(proposal.signature == ProgramSignature(of: activity.candidate))
        #expect((proposal.signature != nil) == (identity.expected == .signature))
    }

    /// The loop the person closes: what a proposal is kept by is what the recognizer finds the answer with.
    @Test(arguments: PersonsAnswer.allCases)
    func `an answer kept by a proposal's signature is found for the program, and it is not proposed again`(
        _ answer: PersonsAnswer
    ) throws {
        var activity = Fixture.activity()
        let signature = try #require(Fixture.proposal(activity)?.signature)
        let recognizer = ToldRecognizer(.empty, answers: [signature: answer])

        activity.personsAnswer = .known(recognizer.answer(about: activity.candidate))
        #expect(PossibleAgentRule.finding(for: activity) == .notProposed(.answered))
    }
}
