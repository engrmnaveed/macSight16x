// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// One meaning of "part of macOS" for the registry's matcher, the resolver and the rule for possible agents
/// (`SigningIdentity.isPartOfMacOS`): the platform flag, which a provider hands on only for Apple's own software. Every
/// signature here is made up, as the sampling provider gives it (its own tests say when it hands the flag on).
struct PartOfMacOSTests {
    struct Row: CustomTestStringConvertible, Sendable {
        let name: String
        let identity: SigningIdentity
        let isPartOfMacOS: Bool

        var testDescription: String {
            name
        }
    }

    static func identity(
        flag: Bool,
        team: String? = nil,
        adHoc: Bool = false,
        _ validity: SignatureValidity
    ) -> SigningIdentity {
        SigningIdentity(
            signingIdentifier: ObservedString("com.example.tool"),
            teamIdentifier: team.map(ObservedString.init),
            isPlatformBinary: flag,
            isAdHoc: adHoc,
            validity: validity
        )
    }

    static let rows = [
        Row(
            name: "the flag with Apple's own signature",
            identity: identity(flag: true, .anchoredToApple), isPartOfMacOS: true
        ),
        Row(
            name: "the flag with a Developer ID signature, which the provider does not hand on",
            identity: identity(flag: false, team: "EXAMPLETM9", .anchoredToApple), isPartOfMacOS: false
        ),
        Row(
            name: "the flag on an ad hoc signature, handed on or not",
            identity: identity(flag: true, adHoc: true, .validWithoutAppleAnchor), isPartOfMacOS: false
        ),
        Row(
            name: "no flag",
            identity: identity(flag: false, .anchoredToApple), isPartOfMacOS: false
        ),
    ]

    static func program(_ path: String, _ row: Row) -> EngineProgram {
        EngineProgram(path: .known(ObservedString(path)), signing: .known(row.identity))
    }

    @Test(arguments: rows)
    func `the registry matches every program but a part of macOS`(_ row: Row) {
        #expect(row.identity.isPartOfMacOS == row.isPartOfMacOS)
        let agent = PossibleAgentFixture.process(300, Self.program("/opt/example/tools/path-agent", row))
        let found = EngineRegistry.matcher().recognize(agent)
        #expect(found?.rule == (row.isPartOfMacOS ? nil : .executablePath))
    }

    /// Over the engine: an agent known by its path starts its session, and a program with none is the system's or its
    /// own.
    @Test(arguments: rows)
    func `the resolver calls only a part of macOS the system, and starts a session for an agent`(_ row: Row) throws {
        var world = EngineWorld()
        var engine = Engine.fixture()
        var next = 0
        let agent = world.start(300, Self.program("/opt/example/tools/path-agent", row))
        let tool = world.start(301, Self.program("/opt/example/bin/example-tool", row))
        engine.run(world, from: &next)

        let first = try #require(engine.answer(for: agent)).attribution
        #expect((first.session?.process == agent) == !row.isPartOfMacOS)
        let second = try #require(engine.answer(for: tool)).attribution
        #expect((second.actor == .system) == row.isPartOfMacOS)
        #expect(second.session == nil)
    }

    @Test(arguments: rows)
    func `the rule for possible agents leaves out only a part of macOS`(_ row: Row) {
        let candidate = Self.program("/opt/example/bin/example-helper", row)
        let finding = PossibleAgentRule.finding(for: PossibleAgentFixture.activity(candidate))
        if row.isPartOfMacOS {
            #expect(finding == .notProposed(.partOfMacOS))
        } else {
            #expect(PossibleAgentReference.Answer(finding) == .proposed)
        }
    }
}
