// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// What the compiler refuses: a public suffix as a domain, repeated identifiers, two scopes for one actor and project,
/// a project scope with no agent, a session twice or with a chain the table cannot hold, and anything past the
/// table's caps or its 4 MiB.
@Suite("Policy compiler: refusals")
struct PolicyCompilerRefusalTests {
    @Test func `a public suffix as a domain is refused unless the entry stops, in either section of the list`() throws {
        for suffix in ["co.uk", "github.io"] {
            let domain = ScopeEntry(.domain(Fixture.domain(suffix)))
            var ask = CompileCase.scope(1)
            ask.alwaysAsk = [domain]
            #expect(
                CompileCase.refusal(CompileCase.policy(scopes: [CompileCase.scope(1, mayReach: [domain])]))
                    == .domainIsPublicSuffix,
                "\(suffix)"
            )
            #expect(CompileCase.refusal(CompileCase.policy(scopes: [ask])) == .domainIsPublicSuffix, "\(suffix)")
            for verdict in [Verdict.pass, .note, .hold] {
                let rule = Rule(id: TableFixture.ruleID(1), subject: .everyone, destination: domain, verdict: verdict)
                #expect(CompileCase.refusal(CompileCase.policy(rules: [rule])) == .domainIsPublicSuffix, "\(suffix)")
            }
            // A Never entry and a Stop rule may name it: they cover the suffix and every name under it.
            let stop = Rule(id: TableFixture.ruleID(1), subject: .everyone, destination: domain, verdict: .stop)
            let never = CompileCase.scope(1, owner: TableFixture.appActor, never: [domain])
            #expect(CompileCase.refusal(CompileCase.policy(rules: [stop])) == nil, "\(suffix)")
            #expect(CompileCase.refusal(CompileCase.policy(scopes: [never])) == nil, "\(suffix)")
            let table = try TableFixture.compiler.compile(CompileCase.policy(scopes: [never], rules: [stop]))
            let entries = table.nameEntries.filter { CompileCase.text(table, $0.name) == suffix }
            #expect(entries.count == 2 && entries.allSatisfy { $0.kind == .domain && $0.terms.verdict == .stop })
            let reference = TableReference(table)
            for name in [suffix, "anyone." + suffix, "a.b." + suffix] {
                let flow = TableReference.Flow(actor: TableFixture.appActor, destination: Fixture.named(name))
                #expect(reference.verdict(flow) == .stop, "\(name)")
            }
            // As an exact host it covers only itself, so it is not refused.
            let host = ScopeEntry(.host(Fixture.domain(suffix)))
            #expect(
                CompileCase.refusal(CompileCase.policy(scopes: [CompileCase.scope(1, mayReach: [host])])) == nil,
                "\(suffix)"
            )
        }
        let registrable = ScopeEntry(.domain(Fixture.domain("example.co.uk")))
        #expect(CompileCase.refusal(CompileCase.policy(scopes: [CompileCase.scope(1, mayReach: [registrable])])) == nil)
    }

    @Test func `a public suffix among a service's domains is refused, and in its shared domains only an ICANN one`()
        throws
    {
        func compiler(_ service: DestinationClasses.Service) throws -> PolicyCompiler {
            try PolicyCompiler(
                registry: TableFixture.registry,
                classes: DestinationClasses(identity: .none, services: [service]),
                suffixes: TableFixture.suffixes
            )
        }
        let empty = CompileCase.policy()
        #expect(try CompileCase.refusal(empty, compiler: compiler(TableFixture.service(
            "one", "code-hosting", domains: ["github.io"]
        ))) == .domainIsPublicSuffix)
        #expect(try CompileCase.refusal(empty, compiler: compiler(TableFixture.service(
            "one", "code-hosting", domains: ["one.example"], shared: ["co.uk"]
        ))) == .sharedDomainIsPublicSuffix)
        #expect(try CompileCase.refusal(empty, compiler: compiler(TableFixture.service(
            "one", "code-hosting", domains: ["one.example"], shared: ["github.io"]
        ))) == nil)
    }

    @Test func `two scopes, rules or grants with one identifier are refused`() throws {
        let one = CompileCase.scope(1)
        var two = CompileCase.scope(1, owner: TableFixture.appActor)
        #expect(CompileCase.refusal(CompileCase.policy(scopes: [one, two])) == .repeatedScopeID)
        two.id = TableFixture.scopeID(2)
        #expect(CompileCase.refusal(CompileCase.policy(scopes: [one, two])) == nil)

        let rule = Rule(
            id: TableFixture.ruleID(1),
            subject: .everyone,
            destination: ScopeEntry(.anywhere),
            verdict: .stop
        )
        var other = Rule(
            id: TableFixture.ruleID(1),
            subject: .actor(.system),
            destination: ScopeEntry(.anywhere),
            verdict: .note
        )
        #expect(CompileCase.refusal(CompileCase.policy(rules: [rule, other])) == .repeatedRuleID)
        other.id = TableFixture.ruleID(2)
        #expect(CompileCase.refusal(CompileCase.policy(rules: [rule, other])) == nil)

        let grant = try Grant.forSession(
            id: TableFixture.grantID(1),
            root: Fixture.root,
            destination: .address(Address.v4("192.0.2.1")),
            issued: TableFixture.issued
        )
        let same = try Grant.forSession(
            id: TableFixture.grantID(1),
            root: Fixture.root,
            destination: .address(Address.v4("192.0.2.2")),
            issued: TableFixture.issued
        )
        #expect(CompileCase.refusal(CompileCase.policy(grants: [grant, same])) == .repeatedGrantID)
    }

    @Test func `two scopes for one actor and project are refused`() {
        #expect(CompileCase
            .refusal(CompileCase.policy(scopes: [CompileCase.scope(1), CompileCase.scope(2)])) ==
            .twoScopesForOneActorAndProject)
        #expect(CompileCase.refusal(CompileCase.policy(scopes: [
            CompileCase.scope(1, project: Fixture.project), CompileCase.scope(2, project: Fixture.project),
        ])) == .twoScopesForOneActorAndProject)
        #expect(CompileCase.refusal(CompileCase.policy(scopes: [
            CompileCase.scope(1, owner: .system), CompileCase.scope(2, owner: .system),
        ])) == .twoScopesForOneActorAndProject)
        #expect(CompileCase.refusal(CompileCase.policy(scopes: [
            CompileCase.scope(1), CompileCase.scope(2, project: Fixture.project), CompileCase.scope(
                3,
                project: TableFixture.otherProject
            ),
            CompileCase.scope(4, owner: Fixture.otherAgentActor),
        ])) == nil)
    }

    @Test func `a project on a scope no agent owns is refused`() {
        #expect(CompileCase.refusal(CompileCase.policy(scopes: [CompileCase.scope(
            1,
            owner: TableFixture.appActor,
            project: Fixture.project
        )]))
            == .projectScopeWithoutAgent)
        #expect(CompileCase.refusal(CompileCase.policy(scopes: [CompileCase.scope(
            1,
            owner: .system,
            project: Fixture.project
        )]))
            == .projectScopeWithoutAgent)
    }

    @Test func `one session listed twice is refused`() throws {
        let first = try FlowSession(root: Fixture.root, kind: .agent, chain: .none, project: .known(Fixture.project))
        let again = try FlowSession(root: Fixture.root, kind: .agent, chain: .notKnown, project: .unknown(.notReported))
        #expect(CompileCase.refusal(CompileCase.policy(), sessions: [first, again]) == .sessionListedTwice)
        #expect(CompileCase.refusal(CompileCase.policy(), sessions: [first, first]) == .sessionListedTwice)
    }

    @Test func `a chain of more than four enclosing sessions, or a negative count left out, is refused`() throws {
        let five = try FlowSession(
            root: Fixture.root,
            kind: .agent,
            chain: SessionChain(
                sessions: (1 ... 5).map { TableFixture.root(pid: Int32($0)) },
                leftOut: 0,
                isComplete: true
            ),
            project: .unknown(.notReported)
        )
        #expect(CompileCase.refusal(CompileCase.policy(), sessions: [five]) == .sessionChainNotValid)
        let negative = try FlowSession(
            root: Fixture.root,
            kind: .agent,
            chain: SessionChain(sessions: [], leftOut: -1, isComplete: true),
            project: .unknown(.notReported)
        )
        #expect(CompileCase.refusal(CompileCase.policy(), sessions: [negative]) == .sessionChainNotValid)
    }

    @Test func `more actors, scopes, rules, grants or sessions than the table holds are refused`() throws {
        let apps = try (0 ... 1024).map { index throws(ModelRefusal) in
            try ActorRef.app(signature: AppSignature(team: "EXAMPLETM0", signingIdentifier: "com.example.a\(index)"))
        }
        #expect(CompileCase.refusal(CompileCase.policy(paused: apps)) == .tooManyRecords(.actors))
        #expect(CompileCase.refusal(CompileCase.policy(paused: Array(apps.dropLast(5)))) == nil)
        let projects = (0 ... TableSection.scopes.maximumCount).map { CompileCase.scope(
            $0, project: ProjectID(rawValue: Fixture.id(0x5000 + $0))
        ) }
        #expect(CompileCase.refusal(CompileCase.policy(scopes: projects)) == .tooManyRecords(.scopes))
        let rules = (0 ... TableSection.rules.maximumCount).map {
            Rule(id: TableFixture.ruleID($0), subject: .everyone, destination: ScopeEntry(.anywhere), verdict: .note)
        }
        #expect(CompileCase.refusal(CompileCase.policy(rules: rules)) == .tooManyRecords(.rules))
        let grants = try (0 ... TableSection.grants.maximumCount).map { index throws(ModelRefusal) in
            try Grant.forSession(
                id: TableFixture.grantID(index),
                root: Fixture.root,
                destination: .address(Address.v4("192.0.2.1")),
                issued: TableFixture.issued
            )
        }
        #expect(CompileCase.refusal(CompileCase.policy(grants: grants)) == .tooManyRecords(.grants))
        let sessions = try (0 ... TableSection.sessions.maximumCount).map { index throws(ModelRefusal) in
            try FlowSession(
                root: TableFixture.root(pid: Int32(index)),
                kind: .agent,
                chain: .none,
                project: .unknown(.notReported)
            )
        }
        #expect(CompileCase.refusal(CompileCase.policy(), sessions: sessions) == .tooManyRecords(.sessions))
    }

    @Test func `more entries, classes, history or string bytes than the table holds are refused`() throws {
        let cap = TableSection.nameEntries.maximumCount
        // Anywhere with as many port ranges as the cap, plus one.
        // Distinct entries past the port numbers: one port each way, then one more with no port.
        func distinct(_ target: ScopeEntry.Target, _ index: Int) -> ScopeEntry {
            index < 131_072
                ? ScopeEntry(
                    target,
                    ports: PortRange(UInt16(index % 65536)),
                    direction: index < 65536 ? .outbound : .inbound
                )
                : ScopeEntry(target)
        }
        let groups = (0 ... cap).map { distinct(.anywhere, $0) }
        #expect(CompileCase
            .refusal(CompileCase.policy(scopes: [CompileCase.scope(1, mayReach: groups)])) ==
            .tooManyRecords(.groupEntries))
        let addresses = (0 ... cap).map { ScopeEntry(.address(.ipv6(high: 0x2001_0DB8 << 32, low: UInt64($0)))) }
        #expect(CompileCase.refusal(CompileCase.policy(scopes: [CompileCase.scope(1, mayReach: addresses)]))
            == .tooManyRecords(.addressEntries))
        let hosts = (0 ... cap).map { distinct(.host(Fixture.domain("h.example")), $0) }
        #expect(CompileCase
            .refusal(CompileCase.policy(scopes: [CompileCase.scope(1, mayReach: hosts)])) ==
            .tooManyRecords(.nameEntries))

        // History past its caps is left out instead: `TableHistoryTests`.
        let blocks = (0 ... TableSection.classes.maximumCount).map {
            try! AddressRange(prefix: .ipv6(high: 0x2001_0DB8 << 32, low: UInt64($0)), length: 128)
        }
        let classes = try DestinationClasses(identity: .none, services: [DestinationClasses.Service(
            key: ServiceKey("many"), category: CategoryKey("analytics"), domains: [], blocks: blocks
        )])
        let compiler = PolicyCompiler(
            registry: TableFixture.registry,
            classes: classes,
            suffixes: TableFixture.suffixes
        )
        #expect(CompileCase.refusal(CompileCase.policy(), compiler: compiler) == .tooManyRecords(.classes))

        // Names of 60 bytes, enough of them to pass 1 MiB of strings.
        let long = (0 ..< 20000).map { index in
            ScopeEntry(.host(Fixture.domain(String(repeating: "n", count: 40) + "\(100_000 + index).x.example")))
        }
        #expect(CompileCase
            .refusal(CompileCase.policy(scopes: [CompileCase.scope(1, mayReach: long)])) == .tooManyRecords(.strings))
    }

    @Test func `a table larger than 4 MiB is refused even with every section under its cap`() {
        // Room is left for the registry defaults' own blocks of this Mac.
        let cap = TableSection.addressEntries.maximumCount - 10
        let addresses = (0 ..< cap).map { ScopeEntry(.address(.ipv6(high: 0x2001_0DB8 << 32, low: UInt64($0)))) }
        let groups = (0 ..< 60000).map { ScopeEntry(.anywhere, ports: PortRange(UInt16($0))) }
        #expect(CompileCase
            .refusal(CompileCase.policy(scopes: [CompileCase.scope(1, mayReach: addresses + groups)])) == .tooLarge)
    }
}
