// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// Entries on a public suffix (M3-22, policy-engine §8.3): one that lets flows through is never in a table, one that
/// notes, holds or stops is there as written, and neither ever makes a compile refuse, so a newer list costs no pause.
@Suite("Policy compiler: public suffixes")
struct PolicyCompilerPublicSuffixTests {
    static func text(_ table: DecisionTable, _ verdict: Verdict) -> [String] {
        table.nameEntries.filter { $0.terms.verdict == verdict }.map { CompileCase.text(table, $0.name) }
    }

    /// Nobody asks for the list of such entries here: the compiler leaves them out by itself.
    @Test func `no kind of entry that lets flows through on a public suffix is in a table`() throws {
        // A list that has the suffix by a rule of either section, and one by a name with no rule for it.
        for suffix in ["co.uk", "github.io"] {
            let policy = SuffixUpdate.everywhere(Fixture.domain(suffix))
            let table = try TableFixture.compiler.compile(policy)
            #expect(Self.text(table, .pass).allSatisfy { $0 != suffix }, "\(suffix)")
            #expect(table.rules.allSatisfy { $0.verdict != .pass }, "\(suffix)")
            // 4 scopes and 6 subjects, 3 entries each.
            for verdict in [Verdict.note, .hold, .stop] {
                let expected = verdict == .note ? 0 : 4 * 3
                #expect(Self.text(table, verdict).count { $0 == suffix } == expected + 6 * 3, "\(suffix) \(verdict)")
            }
            #expect(table.nameEntries.allSatisfy { $0.kind == .domain || CompileCase.text(table, $0.name) != suffix })
            #expect(try TableDecoder.decode(TableEncoder.encode(table)) == table, "\(suffix)")
        }
    }

    @Test func `after an update that names a suffix the rest of the table is as it was, and a new pause is in it`()
        throws
    {
        var policy = SuffixUpdate.everywhere(SuffixUpdate.domain)
        let saved = try AdmittedPolicy(policy)
        let last = try SuffixUpdate.before.compile(saved, generation: 1)
        #expect(Self.text(last, .pass).count { $0 == "hosting.example" } == 4 * 3 + 6 * 3)

        // The person pauses an agent after the update.
        policy.paused.actors = [Fixture.agentActor]
        let admitted = try SuffixUpdate.after.admit(policy, changedFrom: saved)
        let table = try TableDecoder.decode(TableEncoder.encode(
            SuffixUpdate.after.compile(admitted, generation: 2)
        ))
        #expect(PolicyLimit.paused(table) == [ActorName(Fixture.agentActor)])
        let rest = SuffixUpdate.withoutPassing(policy, on: [SuffixUpdate.domain])
        #expect(try table == SuffixUpdate.before.compile(rest, generation: 2))
        // The entries that note, hold and stop are the last table's own, in its order.
        func tightening(_ table: DecisionTable) -> [String] {
            table.nameEntries.filter { $0.terms.verdict != .pass }
                .map { "\(CompileCase.text(table, $0.name)) \($0.kind) \($0.terms)" }
        }
        #expect(tightening(table) == tightening(last))
        #expect(table.rules.map(\.id) == last.rules.filter { $0.verdict != .pass }.map(\.id))
        #expect(table.scopes.count == last.scopes.count)
    }

    /// The trap this rule avoids: an Allow narrowed to the host would be applied before a Stop on the same domain, and
    /// the host the person stopped would pass.
    @Test func `an Allow on a new suffix never comes before a Stop on it`() throws {
        let entry = ScopeEntry(.domain(SuffixUpdate.domain))
        let agent = RuleSubject.actor(Fixture.agentActor)
        let policy = CompileCase.policy(rules: [
            Rule(id: TableFixture.ruleID(1), subject: agent, destination: entry, verdict: .pass),
            Rule(id: TableFixture.ruleID(2), subject: agent, destination: entry, verdict: .stop),
        ])
        for compiler in [SuffixUpdate.before, SuffixUpdate.after] {
            let table = try TableDecoder.decode(TableEncoder.encode(compiler.compile(policy)))
            for name in ["hosting.example", "someone.hosting.example"] {
                let flow = TableReference.Flow(actor: Fixture.agentActor, destination: Fixture.named(name))
                #expect(TableReference(table).verdict(flow) == .stop, "\(name)")
            }
        }
    }

    /// For random policies and a list that names some of their domains: the table is what the old list gives without
    /// the entries left out, and no flow gets a looser verdict. `SIGHT_FUZZ_SEED` sets the first seed and
    /// `SIGHT_FUZZ_COUNT` the number.
    @Test func `for random policies a newer list never loosens a verdict, refuses or loses a pause`() throws {
        let run = FuzzRun(defaultCount: 300)
        var leftOut = 0
        var stricter = 0
        for seed in run.seeds {
            var random = TableRandom(seed: seed ^ 0x5F1)
            let inputs = RandomInputs(seed: seed)
            // A service's own domain on a suffix is the knowledge base's fault, which its reader refuses.
            let services = Set(inputs.classes.services.flatMap { $0.domains + $0.sharedDomains })
            let suffixes = SuffixUpdate.domains(inputs.policy).subtracting(services)
                .sorted { $0.text < $1.text }.filter { _ in random.chance(2) }
            let old = SuffixUpdate.compiler(SuffixUpdate.list([]), classes: inputs.classes)
            let new = SuffixUpdate.compiler(SuffixUpdate.list(suffixes.map(\.text)), classes: inputs.classes)
            #expect(new.suffixes.refusal == nil && new.suffixes.ruleCount == 3 + suffixes.count, "seed \(seed)")

            let last = try old.compile(inputs.policy, sessions: inputs.sessions)
            let table = try new.compile(inputs.policy, sessions: inputs.sessions)
            let rest = SuffixUpdate.withoutPassing(inputs.policy, on: Set(suffixes))
            #expect(try table == old.compile(rest, sessions: inputs.sessions), "seed \(seed)")
            #expect(PolicyLimit.paused(table) == Set(inputs.policy.paused.actors.map(ActorName.init)), "seed \(seed)")
            let isOut = new.entriesOnPublicSuffixes(in: inputs.policy).contains { !$0.isInForce }
            #expect(isOut == (rest != inputs.policy), "seed \(seed)")
            leftOut += isOut ? 1 : 0

            let (before, after) = (TableReference(last), TableReference(table))
            let names = suffixes.flatMap { [$0.text, "x." + $0.text] } + [RandomInputs.name(&random)]
            for name in names {
                for actor in RandomInputs.agents.map({ try! ActorRef.agent(key: $0) }) + [.system] {
                    let root = inputs.sessions.map(\.root).first { $0.agent == actor.agent }
                    let flow = TableReference.Flow(actor: actor, session: root, destination: Fixture.named(name))
                    let (was, isNow) = (before.verdict(flow), after.verdict(flow))
                    #expect(isNow.rank >= was.rank, "seed \(seed): \(name)")
                    stricter += isNow.rank > was.rank ? 1 : 0
                }
            }
        }
        // Enough was drawn for the rule to be tested.
        #expect(leftOut * 5 > run.count)
        #expect(stricter > 0)
    }

    @Test func `a Never entry and a Stop rule on a suffix cover it and every name under it`() throws {
        for suffix in ["co.uk", "github.io"] {
            let domain = ScopeEntry(.domain(Fixture.domain(suffix)))
            let stop = Rule(id: TableFixture.ruleID(1), subject: .everyone, destination: domain, verdict: .stop)
            let never = CompileCase.scope(1, owner: TableFixture.appActor, never: [domain])
            for policy in [CompileCase.policy(rules: [stop]), CompileCase.policy(scopes: [never])] {
                let reference = try TableReference(TableFixture.compiler.compile(policy))
                for name in [suffix, "anyone." + suffix, "a.b." + suffix] {
                    let flow = TableReference.Flow(actor: TableFixture.appActor, destination: Fixture.named(name))
                    #expect(reference.verdict(flow) == .stop, "\(name)")
                }
            }
            // As an exact host it covers only itself, and is in the table whatever it does.
            let host = ScopeEntry(.host(Fixture.domain(suffix)))
            let table = try TableFixture.compiler.compile(
                CompileCase.policy(scopes: [CompileCase.scope(1, mayReach: [host])])
            )
            #expect(Self.text(table, .pass).contains(suffix))
        }
    }
}

/// What the app can ask about entries on public suffixes, and where a new one is refused (M3-22).
@Suite("Policy compiler: which entries are on public suffixes")
struct PublicSuffixEntryTests {
    typealias Place = PublicSuffixEntry.Place

    static let domain = ScopeEntry(.domain(SuffixUpdate.domain))

    static func rule(_ last: Int, _ verdict: Verdict, _ subject: RuleSubject = .everyone) -> Rule {
        Rule(id: TableFixture.ruleID(last), subject: subject, destination: domain, verdict: verdict)
    }

    /// Why the change is refused, or `nil` if it is admitted.
    static func refusal(
        _ policy: Policy,
        from saved: Policy,
        by compiler: PolicyCompiler = SuffixUpdate.after
    ) throws -> CompileRefusal? {
        let saved = try AdmittedPolicy(saved)
        do {
            #expect(try compiler.admit(policy, changedFrom: saved).policy == policy)
            return nil
        } catch {
            return error
        }
    }

    @Test func `the entries on a suffix are listed in the policy's order, with whether each is in force`() {
        var scope = CompileCase.scope(1, mayReach: [ScopeEntry(.anywhere), Self.domain], never: [Self.domain])
        scope.alwaysAsk = [Self.domain]
        let policy = CompileCase.policy(
            scopes: [CompileCase.scope(2, owner: .system), scope],
            rules: [Self.rule(1, .stop), Self.rule(2, .hold), Self.rule(3, .pass), Self.rule(4, .note)]
        )
        let found = SuffixUpdate.after.entriesOnPublicSuffixes(in: policy)
        #expect(found.map(\.place) == [
            .scope(scope.id, .alwaysAsk), .scope(scope.id, .mayReach),
            .rule(TableFixture.ruleID(2)), .rule(TableFixture.ruleID(3)), .rule(TableFixture.ruleID(4)),
        ])
        #expect(found.map(\.isInForce) == [true, false, true, false, true])
        #expect(found.allSatisfy { $0.entry == Self.domain })
        // Under the list the policy was saved with, none.
        #expect(SuffixUpdate.before.entriesOnPublicSuffixes(in: policy).isEmpty)
        // With no list nothing shows which domains are suffixes: such an entry is held as an exact host instead.
        let notKnown = SuffixUpdate.compiler(.notRead)
        #expect(notKnown.entriesOnPublicSuffixes(in: policy).isEmpty)
    }

    @Test func `a new entry on a suffix is refused where the change is saved, unless it stops`() throws {
        let empty = CompileCase.policy()
        for verdict in Verdict.allCases {
            let policy = CompileCase.policy(rules: [Self.rule(1, verdict)])
            let expected: CompileRefusal? = verdict == .stop ? nil : .domainIsPublicSuffix
            #expect(try Self.refusal(policy, from: empty) == expected, "\(verdict)")
            #expect(try Self.refusal(policy, from: empty, by: SuffixUpdate.before) == nil, "\(verdict)")
            // The same rule with another verdict is a new one, unless it now stops.
            let other = CompileCase.policy(rules: [Self.rule(1, verdict == .pass ? .note : .pass)])
            #expect(try Self.refusal(policy, from: other) == expected, "\(verdict)")
        }
        for list in ScopeList.allCases {
            var scope = CompileCase.scope(1)
            switch list {
            case .never: scope.never = [Self.domain]
            case .alwaysAsk: scope.alwaysAsk = [Self.domain]
            case .mayReach: scope.mayReach = [Self.domain]
            }
            let expected: CompileRefusal? = list == .never ? nil : .domainIsPublicSuffix
            #expect(try Self.refusal(CompileCase.policy(scopes: [scope]), from: empty) == expected, "\(list)")
        }
        // An exact host, and a domain under the suffix, may be allowed.
        for target in [ScopeEntry.Target.host(SuffixUpdate.domain), .domain(Fixture.domain("me.hosting.example"))] {
            let scope = CompileCase.scope(1, mayReach: [ScopeEntry(target)])
            #expect(try Self.refusal(CompileCase.policy(scopes: [scope]), from: empty) == nil)
        }
    }

    @Test func `an entry saved before the list named its suffix never makes another change refused`() throws {
        let scope = CompileCase.scope(1, mayReach: [Self.domain])
        let session = Self.rule(1, .pass, Fixture.sessionSubject)
        let saved = CompileCase.policy(scopes: [scope], rules: [session])

        // A pause, a mode, a grant or a scope of another actor.
        var changed = saved
        changed.paused = Policy.Paused(actors: [Fixture.agentActor], allAgents: true)
        changed.mode = .lockdown
        changed.scopes.append(CompileCase.scope(2, owner: .system, mayReach: [ScopeEntry(.anywhere)]))
        #expect(try Self.refusal(changed, from: saved) == nil)
        // A copy of the scope for a project of the same agent, as an added entry may need.
        changed.scopes.append(CompileCase.scope(3, project: Fixture.project, mayReach: [Self.domain]))
        #expect(try Self.refusal(changed, from: saved) == nil)
        // Taking the entry out.
        #expect(try Self.refusal(CompileCase.policy(), from: saved) == nil)

        // For another actor, in another list, on other ports or for another subject, it is new.
        let others = [
            CompileCase.scope(4, owner: Fixture.otherAgentActor, mayReach: [Self.domain]),
            CompileCase.scope(4, project: Fixture.project, mayReach: [ScopeEntry(
                .domain(SuffixUpdate.domain), ports: PortRange(22)
            )]),
        ]
        for other in others {
            var policy = saved
            policy.scopes.append(other)
            #expect(try Self.refusal(policy, from: saved) == .domainIsPublicSuffix)
        }
        var asking = saved
        asking.scopes[0].alwaysAsk = [Self.domain]
        #expect(try Self.refusal(asking, from: saved) == .domainIsPublicSuffix)
        var wider = saved
        wider.rules.append(Self.rule(2, .pass))
        #expect(try Self.refusal(wider, from: saved) == .domainIsPublicSuffix)
    }

    @Test func `a change past the policy's shares is refused for that, as anywhere`() throws {
        let agents = (0 ... 320).map { try! ActorRef.agent(key: AgentKey(rawValue: "p\($0)")) }
        let policy = CompileCase.policy(rules: [Self.rule(1, .pass)], paused: agents)
        #expect(try Self.refusal(policy, from: CompileCase.policy()) == .tooManyPausedActors(count: 321, limit: 320))
    }
}
