// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// What a policy and its pauses are counted to cost the decision table's pool against what compiling them puts there
/// (M3-22): the shares bound the pool only if every string is counted, and stay exact only if nothing more is.
@Suite("Policy: what it adds to the table's pool")
struct PolicyTablePoolTests {
    /// The pool of a policy compiled with a registry and a knowledge base that list nothing: its own strings alone.
    static func pool(_ policy: Policy) throws -> Int {
        try PolicyCompiler(registry: TableFixture.emptyRegistry, classes: .none, suffixes: TableFixture.suffixes)
            .compile(policy)
            .count(.strings)
    }

    /// For random policies with every kind of owner, subject, target and pause, each count is what compiling that part
    /// adds, and no compile of the whole takes more than its inputs do one by one. `SIGHT_FUZZ_SEED` sets the first
    /// seed and `SIGHT_FUZZ_COUNT` the number.
    @Test func `for random policies each count is what compiling adds to the pool`() throws {
        let run = FuzzRun(defaultCount: 300)
        var counted = 0
        var pausesCounted = 0
        for seed in run.seeds {
            let inputs = RandomInputs(seed: seed)
            var unpaused = inputs.policy
            unpaused.paused = .none
            #expect(try Self.pool(unpaused) == inputs.policy.tablePoolBytes, "seed \(seed)")
            var pauses = CompileCase.policy()
            pauses.paused = inputs.policy.paused
            #expect(try Self.pool(pauses) == inputs.policy.paused.tablePoolBytes, "seed \(seed)")

            // The whole, beside the fixture registry and the draw's knowledge base: a string two inputs name is held
            // once, so the pool is never more than the counts add up to.
            let compiler = PolicyCompiler(
                registry: TableFixture.registry,
                classes: inputs.classes,
                suffixes: TableFixture.suffixes
            )
            let data = try compiler.compile(CompileCase.policy()).count(.strings)
            let hosts = TableFixture.registry.tablePoolBytes
            let whole = try compiler.compile(inputs.policy).count(.strings)
            #expect(
                whole <= data + hosts + inputs.policy.tablePoolBytes + inputs.policy.paused.tablePoolBytes,
                "seed \(seed)"
            )
            counted += inputs.policy.tablePoolBytes > 0 ? 1 : 0
            pausesCounted += inputs.policy.paused.tablePoolBytes > 0 ? 1 : 0
        }
        // Enough draws name something for the counts to be tested.
        #expect(counted * 2 > run.count)
        #expect(pausesCounted * 2 > run.count)
    }

    /// Every place a policy names a string, one at a time, with what it costs worked out by hand.
    @Test func `each place a policy names an actor or a destination is counted`() throws {
        let agent = "example-agent".utf8.count + 2
        let other = "other-agent".utf8.count + 2
        let app = (10 + 2) + ("com.example.editor".utf8.count + 2)
        let name = Fixture.domain("api.code.example")
        let host = "api.code.example".utf8.count + 2
        func scope(_ entry: ScopeEntry, _ list: WritableKeyPath<Scope, [ScopeEntry]>) -> Policy {
            var scope = CompileCase.scope(1, owner: .system)
            scope[keyPath: list] = [entry]
            return CompileCase.policy(scopes: [scope])
        }
        func rule(_ subject: RuleSubject, _ target: ScopeEntry.Target = .anywhere) -> Policy {
            let destination = ScopeEntry(target)
            return CompileCase.policy(rules: [
                Rule(id: TableFixture.ruleID(1), subject: subject, destination: destination, verdict: .stop),
            ])
        }
        func grant(_ subject: GrantSubject, _ destination: Grant.Destination) throws -> Policy {
            try CompileCase.policy(grants: [Grant(
                id: TableFixture.grantID(1),
                subject: subject,
                destination: destination,
                kind: .untilTime,
                issued: TableFixture.issued,
                expires: TableFixture.issued.adding(microseconds: 1)
            )])
        }
        let address = Fixture.documentationAddress
        let appScope = CompileCase.scope(1, owner: TableFixture.appActor)
        let cases: [Place] = try [
            Place("an agent's scope", CompileCase.policy(scopes: [CompileCase.scope(1)]), agent),
            Place("an app's scope", CompileCase.policy(scopes: [appScope]), app),
            Place("a domain in Never", scope(ScopeEntry(.domain(name)), \.never), host),
            Place("a host in Always ask", scope(ScopeEntry(.host(name)), \.alwaysAsk), host),
            Place("a category in May reach", scope(ScopeEntry(.category(.analytics)), \.mayReach), 9 + 2),
            Place("a service", scope(ScopeEntry(.service(ServiceKey("one"))), \.never), "one".count + 2),
            Place("a rule for a session", rule(Fixture.sessionSubject), agent),
            Place("a rule for an agent in a project", rule(Fixture.projectSubject), agent),
            Place("a rule for an app", rule(.actor(TableFixture.appActor)), app),
            Place("a rule on a domain", rule(.everyone, .domain(name)), host),
            Place("a grant to a session", grant(Fixture.grantSession, .address(address)), agent),
            Place("a grant to another agent", grant(.actor(Fixture.otherAgentActor), .address(address)), other),
            Place("a grant on a host", grant(.actor(.system), .host(name)), host),
        ]
        for place in cases {
            #expect(place.policy.tablePoolBytes == place.cost, "\(place.what)")
            #expect(place.policy.paused.tablePoolBytes == 0, "\(place.what)")
            #expect(try Self.pool(place.policy) == place.cost, "\(place.what)")
        }
    }

    /// A policy that names a string in one place, and what that costs.
    struct Place {
        let what: String
        let policy: Policy
        let cost: Int

        init(_ what: String, _ policy: Policy, _ cost: Int) {
            self.what = what
            self.policy = policy
            self.cost = cost
        }
    }

    @Test func `what names no string of the policy's costs nothing`() throws {
        let address = Fixture.documentationAddress
        let targets: [ScopeEntry.Target] = [
            .address(address), .range(Address.range("198.51.100.0/24")), .anywhere, .ownModelProvider,
            .connectedServices,
        ]
        let scope = CompileCase.scope(1, owner: .system, mayReach: targets.map { ScopeEntry($0) })
        let rules = targets.enumerated().map {
            Rule(id: TableFixture.ruleID($0), subject: .everyone, destination: ScopeEntry($1), verdict: .note)
        }
        var policy = CompileCase.policy(scopes: [scope], rules: rules, paused: [.system])
        policy.paused.allAgents = true
        #expect(policy.tablePoolBytes == 0)
        #expect(policy.paused.tablePoolBytes == 0)
        #expect(try Self.pool(policy) == 0)
    }

    @Test func `a string is counted once in each share, by its kind and its bytes`() throws {
        // One name as a domain, as a host, in two scopes, a rule and a grant; one agent as an owner and a subject.
        let name = Fixture.domain("api.code.example")
        let grant = try Grant.forSession(
            id: TableFixture.grantID(1),
            root: Fixture.root,
            destination: .host(name),
            issued: TableFixture.issued
        )
        let rule = Rule(
            id: TableFixture.ruleID(1),
            subject: .actor(Fixture.agentActor),
            destination: ScopeEntry(.host(name)),
            verdict: .stop
        )
        let repeated = CompileCase.policy(
            scopes: [
                CompileCase.scope(1, mayReach: [ScopeEntry(.host(name))], never: [ScopeEntry(.domain(name))]),
                CompileCase.scope(2, project: Fixture.project, never: [ScopeEntry(.domain(name))]),
            ],
            rules: [rule],
            grants: [grant]
        )
        #expect(repeated.tablePoolBytes == ("example-agent".count + 2) + ("api.code.example".count + 2))

        // One text as an agent's key, a service's and a category's: three kinds, so three strings.
        let kinds = try CompileCase.policy(scopes: [CompileCase.scope(1, never: [
            ScopeEntry(.service(ServiceKey("example-agent"))), ScopeEntry(.category(CategoryKey("example-agent"))),
        ])])
        #expect(kinds.tablePoolBytes == 3 * ("example-agent".count + 2))

        // Two apps of one team, one of them paused twice: the team once, each identifier once.
        let apps = try ["com.example.a", "com.example.b"].map { identifier throws(ModelRefusal) in
            try ActorRef.app(signature: AppSignature(team: "EXAMPLETM9", signingIdentifier: identifier))
        }
        let team = 10 + 2
        let identifiers = 2 * ("com.example.a".count + 2)
        #expect(CompileCase.policy(paused: apps + [apps[0]]).paused.tablePoolBytes == team + identifiers)

        // An actor paused and with a scope counts in both shares, though the pool holds its key once.
        let both = CompileCase.policy(scopes: [CompileCase.scope(1)], paused: [Fixture.agentActor])
        #expect(both.tablePoolBytes == "example-agent".count + 2)
        #expect(both.paused.tablePoolBytes == "example-agent".count + 2)
        for policy in [repeated, kinds] {
            #expect(try Self.pool(policy) == policy.tablePoolBytes)
        }
        #expect(try Self.pool(both) == both.tablePoolBytes)
    }

    @Test func `the stated large policy costs 153,369 bytes and its pauses 36, and is admitted`() throws {
        let large = TableCostTests.Large()
        #expect(large.policy.tablePoolBytes == 153_369)
        #expect(large.policy.paused.tablePoolBytes == 36)
        #expect(try AdmittedPolicy(large.policy).policy == large.policy)
    }
}
