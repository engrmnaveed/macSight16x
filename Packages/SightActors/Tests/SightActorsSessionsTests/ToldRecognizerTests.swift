// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

// What Sight takes a program for once the person has said what it is (docs/engineering/actors-and-agents.md §5): the
// registry says who it is, the person what it is.

private typealias Fixture = ToldFixture

@Suite("The recognizer made from what the person said")
struct ToldRecognizerTests {
    // MARK: The registry and the person

    /// What the person said of the helper, what the file says of it, and what it is then taken for.
    struct Row: CustomTestStringConvertible, Sendable {
        let answer: PersonsAnswer?
        let listing: ToldFixture.Listing
        let expected: AgentMatch?
        let kind: SessionKind?

        init(_ answer: PersonsAnswer?, _ listing: ToldFixture.Listing, _ expected: AgentMatch?, _ kind: SessionKind?) {
            self.answer = answer
            self.listing = listing
            self.expected = expected
            self.kind = kind
        }

        var testDescription: String {
            "said \(answer.map { "\($0)" } ?? "nothing"), listed as \(listing)"
        }
    }

    private static let told = AgentMatch(agent: ToldFixture.told, rule: .codeSignature)
    private static let listed = AgentMatch(agent: ToldFixture.listed, rule: .codeSignature)
    private static let placed = AgentMatch(agent: ToldFixture.listed, rule: .executablePath)

    static let rows: [Row] = [
        Row(nil, .nothing, nil, nil),
        Row(nil, .agent, listed, .agent),
        Row(nil, .bot, listed, .bot),
        Row(nil, .partOfAnAgent, nil, nil),
        Row(nil, .app, nil, nil),
        Row(nil, .agentByPath, placed, .agent),
        // The file does not know it: the person's word alone.
        Row(.agent, .nothing, told, .agent),
        Row(.bot, .nothing, told, .bot),
        // The file knows it as an agent or a bot: its key, and what the person said it is.
        Row(.agent, .agent, listed, .agent),
        Row(.bot, .agent, listed, .bot),
        Row(.agent, .bot, listed, .agent),
        Row(.bot, .bot, listed, .bot),
        // The file has it start no session: the person's word again.
        Row(.agent, .partOfAnAgent, told, .agent),
        Row(.bot, .partOfAnAgent, told, .bot),
        Row(.agent, .app, told, .agent),
        Row(.bot, .app, told, .bot),
        // The file knows it by its place alone, which ties no signature to the entry: the entry keeps its kind.
        Row(.agent, .agentByPath, placed, .agent),
        Row(.bot, .agentByPath, placed, .agent),
    ] + ToldFixture.Listing.allCases.map { Row(.app, $0, nil, nil) }

    @Test func `every answer is held against every way a file can list a program`() {
        #expect(Self.rows.count == (PersonsAnswer.allCases.count + 1) * ToldFixture.Listing.allCases.count)
        #expect(Set(Self.rows.map(\.testDescription)).count == Self.rows.count)
    }

    @Test(arguments: rows)
    func `the registry says who a program is, and the person what it is`(_ row: Row) {
        let recognizer = Fixture.recognizer(row.listing, said: row.answer)
        let match = recognizer.sessionRoot(Fixture.record(.helper))

        #expect(match == row.expected)
        #expect(match.flatMap { recognizer.facts(of: $0.agent) }?.kind == row.kind)
        #expect(recognizer.answer(about: Fixture.record(.helper)) == row.answer)
    }

    @Test(arguments: rows)
    func `what the registry says of other programs stays as it was`(_ row: Row) {
        let recognizer = Fixture.recognizer(row.listing, said: row.answer)
        let matcher = Fixture.matcher(row.listing)
        let others: [EngineProgram] = [.agent, .otherAgent, .pathAgent, .bot, .shell, .node, .terminal, .unreadable]

        for program in others {
            let record = Fixture.record(program)
            #expect(recognizer.sessionRoot(record) == matcher.sessionRoot(record))
            #expect(recognizer.answer(about: record) == nil)
        }
        for key in [EngineRegistry.agent, EngineRegistry.otherAgent, EngineRegistry.pathAgent, EngineRegistry.bot] {
            #expect(recognizer.facts(of: key) == matcher.facts(of: key))
        }
    }

    @Test func `a told agent has no surface and no preset, since nobody said; a listed one keeps the file's`() {
        let told = Fixture.recognizer(said: .bot).facts(of: Fixture.told)
        let listed = Fixture.recognizer(.agent, said: .bot).facts(of: Fixture.listed)

        #expect(told == SessionAgentFacts(kind: .bot, surface: nil, defaultScope: nil))
        #expect(listed == SessionAgentFacts(kind: .bot, surface: .cli, defaultScope: .modelOnly))
        #expect(Fixture.recognizer(said: .app).facts(of: Fixture.told) == nil)
        #expect(Fixture.recognizer(said: nil).facts(of: Fixture.told) == nil)
    }

    /// An entry that lists two programs, with what the person said of each, and the kind the entry then has.
    @Test(arguments: [
        ([PersonsAnswer.bot, .bot], SessionKind.bot),
        ([.bot, .agent], .agent),
        ([.agent, .bot], .agent),
        // Just an app says that this one starts no session, and nothing of the entry.
        ([.bot, .app], .bot),
        ([.app, .app], .agent),
    ])
    func `two answers about one entry that disagree leave it the registry's kind`(
        answers: [PersonsAnswer],
        kind: SessionKind
    ) {
        let programs = [Fixture.helper, Fixture.signature(of: .search)]
        let recognizer = ToldRecognizer(
            Fixture.matcherOfTwo(),
            answers: Dictionary(uniqueKeysWithValues: zip(programs, answers))
        )

        #expect(recognizer.facts(of: Fixture.listed)?.kind == kind)
    }

    // MARK: Which programs an answer is about

    @Test func `an answer is about every program with its signature, wherever it is`() {
        let moved = EngineProgram.helper.at("/Applications/Example Helper.app/Contents/MacOS/renamed")

        #expect(Fixture.recognizer(said: .agent).sessionRoot(Fixture.record(moved)) == Self.told)
    }

    /// The helper with one thing changed about how it runs.
    static let notTheHelper: [(name: String, program: EngineProgram)] = [
        ("signed ad hoc", .helper.with { $0.isAdHoc = true }),
        ("a signature not valid", .helper.with { $0.validity = .invalid }),
        ("a signature not checked", .helper.with { $0.validity = .notChecked }),
        ("no Apple anchor", .helper.with { $0.validity = .validWithoutAppleAnchor }),
        ("no signature read yet", EngineProgram.helper.unread),
        ("another team", .helper.with { $0.teamIdentifier = ObservedString("EXAMPLETM8") }),
        ("another identifier", .helper.with { $0.signingIdentifier = ObservedString("com.example.helper2") }),
        ("another letter case", .helper.with { $0.signingIdentifier = ObservedString("com.example.Helper") }),
        ("no path", EngineProgram(path: .unknown(.notReported), signing: EngineProgram.helper.signing)),
    ]

    @Test(arguments: notTheHelper)
    func `a program that does not carry the signature is not the one the person meant`(
        name: String,
        program: EngineProgram
    ) {
        for answer in PersonsAnswer.allCases {
            let recognizer = Fixture.recognizer(said: answer)
            #expect(recognizer.answer(about: Fixture.record(program)) == nil, "\(name)")
            #expect(recognizer.sessionRoot(Fixture.record(program)) == nil, "\(name)")
        }
    }

    @Test(arguments: ["node", "python3.13", "zsh", "env"])
    func `a listed interpreter never matches an answer, though one is kept for its signature`(name: String) {
        // The answer was given while no list had this program; a later version of Sight has it on its list.
        let runner = EngineProgram.helper.at("/opt/example/bin/" + name)

        for answer in PersonsAnswer.allCases {
            let recognizer = Fixture.recognizer(said: answer)
            #expect(recognizer.answer(about: Fixture.record(runner)) == nil)
            #expect(recognizer.sessionRoot(Fixture.record(runner)) == nil)
            // What the registry says of such a program by its signature is not the person's answer, and stays.
            #expect(
                Fixture.recognizer(.agent, said: answer).sessionRoot(Fixture.record(runner))
                    == Fixture.matcher(.agent).sessionRoot(Fixture.record(runner))
            )
        }
    }

    // MARK: The key of a told agent

    @Test func `the key is of the signature alone, the same on every Mac and in every run`() {
        // `printf 'told-agent-1:EXAMPLETM9:com.example.helper' | shasum -a 256`, its first 32 digits.
        #expect(Fixture.told.rawValue == "told-edb835ad839d5e50e6fa31df01cf651e")
        #expect(AgentKey(toldFor: Fixture.signature(of: .helper.at("/opt/example/moved"))) == Fixture.told)
    }

    @Test func `programs that differ in one byte of their signatures get two keys`() {
        let programs: [EngineProgram] = [
            .helper, .search, .build, .chat,
            .helper.with { $0.signingIdentifier = ObservedString("com.example.Helper") },
            .helper.with { $0.teamIdentifier = ObservedString("EXAMPLETM8") },
        ]

        #expect(Set(programs.map { AgentKey(toldFor: Fixture.signature(of: $0)) }).count == programs.count)
    }

    @Test func `no registry file can list a told key, though it is a key by the registry's own rule`() {
        let told = Fixture.told.rawValue
        let entry = Fixture.entry(.agent) ?? ""
        func refusal(_ key: String) -> RegistryRefusal? {
            let bytes = AgentsFile.file(
                sequence: 1, agents: entry.replacingOccurrences(of: "listed-helper", with: key)
            )
            do {
                _ = try AgentRegistry(decoding: bytes)
                return nil
            } catch {
                return error
            }
        }

        #expect(refusal(told) == .reservedKey)
        // The same text without the reserved start is a key a file may use.
        #expect(refusal("x" + told) == nil)
    }

    @Test func `the bundled registry lists no such key`() throws {
        let bundled = try AgentRegistry(decoding: Repository.bytes(ShippedRegistryTests.path))

        #expect(!bundled.entries.isEmpty)
        #expect(!bundled.entries.contains { $0.key.rawValue.hasPrefix(AgentKey.toldPrefix) })
    }

    // MARK: What counts as a change of file

    @Test func `with nothing said it is the registry's matcher`() {
        for listing in ToldFixture.Listing.allCases {
            let matcher = Fixture.matcher(listing)
            let recognizer = ToldRecognizer(matcher, answers: [:])
            #expect(recognizer.identity == matcher.identity)
            #expect(recognizer.fullIdentity == matcher.fullIdentity)
            #expect(recognizer.sessionRoot(Fixture.record(.helper)) == matcher.sessionRoot(Fixture.record(.helper)))
        }
    }

    @Test func `each answer that changes what is recognized is another identity, and the file's own stays`() {
        let matcher = Fixture.matcher(.nothing)
        let identities = ([nil] + PersonsAnswer.allCases).map { Fixture.recognizer(said: $0).fullIdentity }

        #expect(Set(identities).count == identities.count)
        #expect(identities.allSatisfy { $0.registry == matcher.identity })
        let bot = Fixture.recognizer(.agent, said: .bot).fullIdentity
        #expect(Fixture.recognizer(.agent, said: .bot).fullIdentity == bot)
        #expect(Fixture.recognizer(.agent, sequence: 2, said: .bot).fullIdentity != bot)
    }

    /// What the file says of the helper, the answer, and whether the answer says anything the file does not.
    @Test(arguments: [
        (ToldFixture.Listing.agent, PersonsAnswer.agent, false), (.agent, .bot, true),
        (.bot, .bot, false), (.bot, .agent, true),
        (.partOfAnAgent, .agent, true), (.app, .agent, true),
        // The file knows it at one place alone; the answer is about it at any.
        (.agentByPath, .agent, true),
    ])
    func `saying what the file says already is no change of file`(
        listing: ToldFixture.Listing,
        answer: PersonsAnswer,
        isChange: Bool
    ) {
        let said = Fixture.recognizer(listing, said: answer)

        #expect((said.fullIdentity != Fixture.matcher(listing).fullIdentity) == isChange)
        #expect(said.answer(about: Fixture.record(.helper)) == answer)
    }

    @Test(arguments: ToldFixture.Listing.allCases)
    func `just an app is no change of file for a program the file starts no session from`(
        _ listing: ToldFixture.Listing
    ) {
        let matcher = Fixture.onlyMatcher(listing)
        let recognizer = ToldRecognizer(matcher, answers: [Fixture.helper: .app])

        #expect(
            (recognizer.fullIdentity == matcher.fullIdentity) == [.nothing, .partOfAnAgent, .app].contains(listing)
        )
    }

    @Test func `with an agent known by its place alone, just an app is a change: that program could be put there`() {
        // The engine's fixture file has such an agent, and any program at its place is taken for it.
        let atThePlace = EngineProgram(path: EngineProgram.pathAgent.path, signing: EngineProgram.helper.signing)
        let recognizer = Fixture.recognizer(said: .app)

        #expect(Fixture.matcher(.nothing).sessionRoot(Fixture.record(atThePlace)) != nil)
        #expect(recognizer.sessionRoot(Fixture.record(atThePlace)) == nil)
        #expect(recognizer.fullIdentity != Fixture.matcher(.nothing).fullIdentity)
    }

    @Test func `two with one identity give one answer for every program`() {
        // Answers a recognizer leaves out of its identity are answers that change nothing: any program, anywhere.
        let programs: [EngineProgram] = [
            .helper, .helper.at("/opt/example/tools/path-agent"), .helper.at("/opt/example/bin/example-agent"), .agent,
            .agent.at("/opt/example/tools/path-agent"), .otherAgent, .search, .pathAgent, .shell, .unreadable,
        ]
        let signatures = [Fixture.helper, Fixture.signature(of: .agent), Fixture.signature(of: .search)]
        var seen: [RecognizerIdentity: (found: [AgentMatch?], facts: [SessionAgentFacts?])] = [:]
        var shared = 0
        let files = [.empty, EngineRegistry.matcher(), EngineRegistry.matcher(agentPath: true), Fixture.matcherOfTwo()]
            + ToldFixture.Listing.allCases.flatMap { [Fixture.matcher($0), Fixture.onlyMatcher($0)] }
        for matcher in files {
            for said in Self.everyAnswer(to: signatures) {
                let recognizer = ToldRecognizer(matcher, answers: said)
                let found = programs.map { recognizer.sessionRoot(Fixture.record($0)) }
                let facts = found.map { $0.flatMap { recognizer.facts(of: $0.agent) } }
                if let before = seen.updateValue((found, facts), forKey: recognizer.fullIdentity) {
                    #expect(before.found == found && before.facts == facts)
                    shared += 1
                }
                // What it recognizes, it has facts of.
                #expect(zip(found, facts).allSatisfy { ($0 == nil) == ($1 == nil) })
            }
        }
        #expect(shared > 0)
    }

    /// Every way to answer about these programs, silence included.
    static func everyAnswer(to signatures: [ProgramSignature]) -> [[ProgramSignature: PersonsAnswer]] {
        signatures.reduce([[:]]) { all, signature in
            all.flatMap { said in
                [said] + PersonsAnswer.allCases.map { said.merging([signature: $0]) { _, new in new } }
            }
        }
    }
}
