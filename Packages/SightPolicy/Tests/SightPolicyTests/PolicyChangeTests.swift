// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// A change alters exactly one grant or one entry of one scope, and a scope is copied for a project that has none.
@Suite("Policy changes")
struct PolicyChangeTests {
    static let entry = ScopeEntry(.host(Fixture.domain("drop.example")))
    static let newScope = ScopeID(rawValue: Fixture.id(0x90))
    static let otherProject = ProjectID(rawValue: Fixture.id(0xA2))

    static func scope(_ id: Int, _ preset: Preset = .assistantBot, project: ProjectID?) -> Scope {
        var scope = preset.scope(id: ScopeID(rawValue: Fixture.id(id)), owner: Fixture.agentActor, project: project)
        scope.never = [ScopeEntry(.domain(Fixture.domain("never.example")))]
        scope.alwaysAsk = [ScopeEntry(.domain(Fixture.domain("ask.example")))]
        return scope
    }

    static func policy(_ scopes: [Scope]) -> Policy {
        Policy(
            generation: 41, mode: .guard, scopes: scopes, rules: [], grants: [], paused: .none, settings: .standard
        )
    }

    static func addition(
        _ list: ScopeList = .mayReach,
        project: ProjectID? = Fixture.project
    ) -> PolicyChange {
        .addition(ScopeAddition(
            owner: Fixture.agentActor, project: project, list: list, entry: entry, newScope: newScope,
            startingFrom: .modelOnly
        ))
    }

    @Test(arguments: ScopeList.allCases)
    func `an entry joins the end of one list of the project's own scope`(_ list: ScopeList) {
        let policy = Self.policy([Self.scope(1, project: nil), Self.scope(2, project: Fixture.project)])
        var expected = policy
        expected.generation = 42
        switch list {
        case .never: expected.scopes[1].never.append(Self.entry)
        case .alwaysAsk: expected.scopes[1].alwaysAsk.append(Self.entry)
        case .mayReach: expected.scopes[1].mayReach.append(Self.entry)
        }
        #expect(policy.applying(Self.addition(list)) == expected)
    }

    @Test func `a project with no scope of its own gets a copy of the default one, and the default stays`() {
        let scopes = [Self.scope(1, project: nil), Self.scope(2, project: Self.otherProject)]
        var made = scopes[0]
        made.id = Self.newScope
        made.project = Fixture.project
        made.mayReach.append(Self.entry)
        #expect(Self.policy(scopes).applying(Self.addition()).scopes == scopes + [made])
    }

    @Test func `an actor with no scope at all starts on the preset given`() {
        var made = Preset.modelOnly.scope(id: Self.newScope, owner: Fixture.agentActor, project: Fixture.project)
        made.mayReach.append(Self.entry)
        #expect(Self.policy([]).applying(Self.addition()).scopes == [made])
    }

    @Test func `with no project the default scope takes the entry`() {
        let scopes = [Self.scope(1, project: nil), Self.scope(2, project: Fixture.project)]
        let policy = Self.policy(scopes).applying(Self.addition(project: nil))
        #expect(policy.scopes[0].mayReach == scopes[0].mayReach + [Self.entry])
        #expect(policy.scopes[1] == scopes[1])
    }

    @Test func `a change that is there already changes nothing, not even the generation`() throws {
        let grant = try PolicyChange.grant(.forSession(
            id: GrantID(rawValue: Fixture.id(5)), root: Fixture.root, destination: .host(Fixture.domain("a.example")),
            issued: ManualClock().now.wall
        ))
        let policy = Self.policy([Self.scope(1, project: nil)])
            .applying(Self.addition(project: nil))
            .applying(grant)
        #expect(policy.generation == 43)
        #expect(policy.applying(Self.addition(project: nil)) == policy)
        #expect(policy.applying(grant) == policy)
        // In effect for the project already, through the default scope.
        #expect(policy.applying(Self.addition()) == policy)
    }

    /// A grant from `start` to `end`, in seconds from a fixed time.
    static func grant(_ id: Int, from start: Int64, until end: Int64) -> Grant {
        let now = ManualClock().now.wall
        return try! Grant(
            id: GrantID(rawValue: Fixture.id(id)), subject: .actor(Fixture.agentActor),
            destination: .host(Fixture.domain("a.example")), kind: .untilTime,
            issued: now.adding(microseconds: start * 1_000_000), expires: now.adding(microseconds: end * 1_000_000)
        )
    }

    /// Nothing else removes them, and the table takes 4,096 grants.
    @Test func `a grant that is added takes the place of those that had run out by then`() {
        var policy = Self.policy([])
        policy.grants = [
            Self.grant(1, from: 0, until: 3599), Self.grant(2, from: 0, until: 3600), Self.grant(
                3,
                from: 1,
                until: 3601
            ),
        ]
        let added = Self.grant(4, from: 3600, until: 7200)
        #expect(policy.applying(.grant(added)).grants == [policy.grants[2], added])
        // One that is there already changes nothing, whatever else has run out.
        #expect(policy.applying(.grant(policy.grants[2])) == policy)
    }
}
