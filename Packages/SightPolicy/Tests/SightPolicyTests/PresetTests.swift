// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
import SightPolicy
import Testing

/// Each preset is a literal copy of a row of policy-engine §3's table. A change to a preset that the table does not
/// make fails here, and so does one the table makes that the presets do not follow.
@Suite("Presets")
struct PresetTests {
    /// "This Mac only (loopback)": loopback and the unspecified addresses, which reach this Mac too.
    static let thisMacOut = [
        ScopeEntry(.range(Address.range("127.0.0.0/8")), direction: .outbound),
        ScopeEntry(.range(Address.range("0.0.0.0/32")), direction: .outbound),
        ScopeEntry(.range(Address.range("::1/128")), direction: .outbound),
        ScopeEntry(.range(Address.range("::/128")), direction: .outbound),
    ]

    /// A row of the table.
    struct Row {
        let key: PresetKey
        let mayReach: [ScopeEntry]
        let onNew: OnNew

        init(_ key: PresetKey, _ mayReach: [ScopeEntry], _ onNew: OnNew) {
            self.key = key
            self.mayReach = mayReach
            self.onNew = onNew
        }
    }

    /// policy-engine §3, one row per preset, written out again by hand.
    static let table: [Row] = [
        // Coding agent | The agent's own model provider; code hosting; package registries; documentation; this Mac
        // only (loopback); services learned for this project during Watch | Score decides between Note and Hold.
        // The services learned are added by the learning summary (M3-13), not by the preset.
        Row(
            .codingAgent,
            [
                ScopeEntry(.ownModelProvider),
                ScopeEntry(.category(try! CategoryKey("code-hosting"))),
                ScopeEntry(.category(try! CategoryKey("package-registries"))),
                ScopeEntry(.category(try! CategoryKey("documentation"))),
            ] + thisMacOut,
            .scored
        ),
        // Model only | The agent's own model provider; loopback | Stop
        Row(.modelOnly, [ScopeEntry(.ownModelProvider)] + thisMacOut, .stop),
        // Trusted | Everything | Note
        Row(.trusted, [ScopeEntry(.anywhere)], .note),
        // Assistant bot | Its model provider; the services it is connected to; inbound from this Mac only | Hold
        Row(
            .assistantBot,
            [
                ScopeEntry(.ownModelProvider),
                ScopeEntry(.connectedServices),
                ScopeEntry(.range(Address.range("127.0.0.0/8")), direction: .inbound),
                ScopeEntry(.range(Address.range("::1/128")), direction: .inbound),
            ],
            .hold
        ),
        // Custom | Whatever the person sets | Whatever the person sets. It starts empty, and the score decides.
        Row(.custom, [], .scored),
    ]

    @Test func `every preset equals its row of policy-engine §3`() {
        #expect(Preset.all.map(\.key) == Self.table.map(\.key))
        for row in Self.table {
            let preset = Preset.named(row.key)
            #expect(preset.key == row.key)
            #expect(preset.mayReach == row.mayReach, "\(row.key)")
            #expect(preset.onNew == row.onNew, "\(row.key)")
        }
    }

    @Test func `every preset has a row, and the registry's presets name theirs`() {
        #expect(Set(PresetKey.allCases) == Set(Self.table.map(\.key)))
        #expect(PresetKey(RegistryEntry.ScopePreset.codingAgent) == .codingAgent)
        #expect(PresetKey(RegistryEntry.ScopePreset.modelOnly) == .modelOnly)
        #expect(PresetKey(RegistryEntry.ScopePreset.assistantBot) == .assistantBot)
        for preset in RegistryEntry.ScopePreset.allCases {
            #expect(PresetKey(preset).rawValue == preset.rawValue)
        }
    }

    /// An app, macOS and an agent the registry does not have start on Custom, under which the score decides.
    @Test func `an actor with no scope starts on the registry's preset, or on Custom`() throws {
        let compiler = TableFixture.compiler
        for entry in compiler.registry.entries where entry.kind != .app {
            #expect(try compiler.startingPreset(of: .agent(key: entry.key)) == PresetKey(entry.defaultScope))
        }
        let unlisted = try ActorRef.agent(key: AgentKey(rawValue: "not-in-the-registry"))
        for owner in [TableFixture.appActor, .system, unlisted] {
            #expect(compiler.startingPreset(of: owner) == .custom)
        }
    }

    @Test func `a scope made from a preset copies its list and setting and nothing else`() {
        let owner = Fixture.agentActor
        let scope = Preset.modelOnly.scope(id: ScopeID(rawValue: Fixture.id(7)), owner: owner, project: Fixture.project)
        #expect(scope.owner == owner)
        #expect(scope.project == Fixture.project)
        #expect(scope.mayReach == Preset.modelOnly.mayReach)
        #expect(scope.alwaysAsk.isEmpty)
        #expect(scope.never.isEmpty)
        #expect(scope.onNew == .stop)
        #expect(scope.preset == .modelOnly)
        #expect(scope.entries(.mayReach) == scope.mayReach)
    }

    @Test func `the Coding agent preset reaches what it lists on the stand-in knowledge base`() {
        let expansion = StandInExpansion()
        func reaches(_ destination: FlowDestination) -> Bool {
            Preset.codingAgent.mayReach.contains {
                $0.match(destination, effect: .loosens, agent: Fixture.agent, expansion: expansion) == .confirmed
            }
        }
        #expect(reaches(Fixture.named("api.model.example")))
        #expect(reaches(Fixture.named("api.code.example")))
        #expect(reaches(Fixture.at(Address.v4("127.0.0.1"))))
        #expect(reaches(Fixture.at(Address.v6("::1"))))
        #expect(reaches(Fixture.at(Address.v4("0.0.0.0"))))
        #expect(!reaches(Fixture.named("paste.example")))
        #expect(!reaches(Fixture.destination([Fixture.name("api.code.example", .tlsClientHello)])))
        #expect(!reaches(Fixture.destination(address: Address.v4("127.0.0.1"), direction: .known(.inbound))))
    }

    /// The review's probe: under the Assistant bot preset, an inbound flow from 0.0.0.0 port 68 (a DHCP client's
    /// source) is outside the scope, as one from any other address on the network is.
    @Test func `inbound from this Mac is loopback alone, never the unspecified address`() {
        let scope = Preset.assistantBot.scope(
            id: ScopeID(rawValue: Fixture.id(3)),
            owner: Fixture.agentActor,
            project: nil
        )
        func inbound(_ address: String, port: UInt16) -> MatchUse? {
            let flow = Fixture.destination(address: Address.any(address), port: port, direction: .known(.inbound))
            return scope.use(.mayReach, for: flow, expansion: StandInExpansion())
        }
        #expect(inbound("0.0.0.0", port: 68) == nil)
        #expect(inbound("::", port: 546) == nil)
        #expect(inbound("192.0.2.50", port: 68) == nil)
        #expect(scope.onNew == .hold)
        #expect(inbound("127.0.0.1", port: 50000) == .decides)
        #expect(inbound("::1", port: 50000) == .decides)
        // Outbound, the unspecified address is this Mac.
        let modelOnly = Preset.modelOnly.scope(
            id: ScopeID(rawValue: Fixture.id(4)),
            owner: Fixture.agentActor,
            project: nil
        )
        let outbound = Fixture.destination(address: Address.v4("0.0.0.0"), port: 8080)
        #expect(modelOnly.use(.mayReach, for: outbound, expansion: StandInExpansion()) == .decides)
    }

    /// A scope and a rule pass their agent on, so an entry for the agent's own model provider matches through them.
    @Test func `the agent's own model provider matches through a scope and through a rule`() {
        let scope = Preset.modelOnly.scope(
            id: ScopeID(rawValue: Fixture.id(5)),
            owner: Fixture.agentActor,
            project: nil
        )
        let flow = Fixture.named("api.model.example")
        #expect(scope.use(.mayReach, for: flow, expansion: StandInExpansion()) == .decides)
        let rule = Rule(
            id: RuleID(rawValue: Fixture.id(6)),
            subject: .actor(Fixture.agentActor),
            destination: ScopeEntry(.ownModelProvider),
            verdict: .stop
        )
        #expect(rule.use(for: flow, expansion: StandInExpansion()) == .decides)
        let forOther = Preset.modelOnly.scope(
            id: ScopeID(rawValue: Fixture.id(7)),
            owner: Fixture.otherAgentActor,
            project: nil
        )
        #expect(forOther.use(.mayReach, for: flow, expansion: StandInExpansion()) == nil)
    }
}
