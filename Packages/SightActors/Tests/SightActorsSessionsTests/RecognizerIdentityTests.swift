// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

// Which answers of the person are a change of file to the engine (docs/engineering/actors-and-agents.md §5): those
// that add a program to what is recognized, or take one from it, and no other.

private typealias Fixture = ToldFixture

@Suite("What a recognizer is told apart by")
struct RecognizerIdentityTests {
    @Test func `each answer that changes what is recognized is another identity, and the file's own stays`() {
        let matcher = Fixture.matcher(.nothing)
        let identities = [nil, .agent, .app].map { Fixture.recognizer(said: $0).fullIdentity }

        #expect(Set(identities).count == identities.count)
        #expect(identities.allSatisfy { $0.registry == matcher.identity })
        let agent = Fixture.recognizer(said: .agent).fullIdentity
        #expect(Fixture.recognizer(sequence: 2, said: .agent).fullIdentity != agent)
    }

    @Test(arguments: ToldFixture.Listing.allCases)
    func `an agent and a bot are recognized alike, so calling one the other is no change of file`(
        _ listing: ToldFixture.Listing
    ) {
        let agent = Fixture.recognizer(listing, said: .agent)
        let bot = Fixture.recognizer(listing, said: .bot)

        #expect(agent.fullIdentity == bot.fullIdentity)
        #expect(agent.sessionRoot(Fixture.record(.helper)) == bot.sessionRoot(Fixture.record(.helper)))
    }

    /// What the file says of the helper, the answer, and whether the answer adds the helper to what is recognized.
    @Test(arguments: [
        (ToldFixture.Listing.agent, PersonsAnswer.agent, false), (.agent, .bot, false),
        (.bot, .bot, false), (.bot, .agent, false),
        (.partOfAnAgent, .agent, true), (.app, .agent, true),
        // The file knows it at one place alone; the answer is about it at any.
        (.agentByPath, .agent, true),
    ])
    func `an answer about an agent the file knows by its signature is no change of file, whatever its kind`(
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

    @Test func `two with one identity recognize the same in every program, and differ in kinds alone`() {
        // Answers a recognizer leaves out of its identity change nothing that is recognized: any program, anywhere.
        let programs: [EngineProgram] = [
            .helper, .helper.at("/opt/example/tools/path-agent"), .helper.at("/opt/example/bin/example-agent"), .agent,
            .agent.at("/opt/example/tools/path-agent"), .otherAgent, .search, .pathAgent, .shell, .unreadable,
        ]
        let signatures = [Fixture.helper, Fixture.signature(of: .agent), Fixture.signature(of: .search)]
        var seen: [RecognizerIdentity: (found: [AgentMatch?], facts: [SessionAgentFacts?])] = [:]
        var shared = 0
        var ofAnotherKind = 0
        let files = [.empty, EngineRegistry.matcher(), EngineRegistry.matcher(agentPath: true), Fixture.matcherOfTwo()]
            + ToldFixture.Listing.allCases.flatMap { [Fixture.matcher($0), Fixture.onlyMatcher($0)] }
        for matcher in files {
            for said in Self.everyAnswer(to: signatures) {
                let recognizer = ToldRecognizer(matcher, answers: said)
                let found = programs.map { recognizer.sessionRoot(Fixture.record($0)) }
                let facts = found.map { $0.flatMap { recognizer.facts(of: $0.agent) } }
                if let before = seen.updateValue((found, facts), forKey: recognizer.fullIdentity) {
                    #expect(before.found == found)
                    #expect(before.facts.map(Self.asAnAgent) == facts.map(Self.asAnAgent))
                    shared += 1
                    ofAnotherKind += before.facts == facts ? 0 : 1
                }
                // What it recognizes, it has facts of.
                #expect(zip(found, facts).allSatisfy { ($0 == nil) == ($1 == nil) })
            }
        }
        #expect(shared > ofAnotherKind)
        #expect(ofAnotherKind > 0)
    }

    /// What is known of an agent without its kind.
    static func asAnAgent(_ facts: SessionAgentFacts?) -> SessionAgentFacts? {
        facts.map { SessionAgentFacts(kind: .agent, surface: $0.surface, defaultScope: $0.defaultScope) }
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
