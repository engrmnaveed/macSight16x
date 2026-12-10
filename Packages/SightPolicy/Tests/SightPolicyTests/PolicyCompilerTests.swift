// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// What the compiler compiles: registry defaults, model hosts, categories, the suffix list, sessions and history,
/// always in one order whatever order the policy lists things in.
@Suite("Policy compiler")
struct PolicyCompilerTests {
    @Test func `agents and bots with no default scope get the registry's preset, and an app never does`() throws {
        let table = TableFixture.table
        let registryScopes = table.scopes.filter(\.fromRegistry)
        let owners = registryScopes.map { CompileCase.text(table, table.actors[Int($0.owner)].first) }
        // example-agent has a default scope of its own; example-app is an app.
        #expect(Set(owners) == ["example-bot", "other-agent"])
        for scope in registryScopes {
            #expect(scope.project == nil && scope.id == UUIDWords.zero)
            #expect(table.actors[Int(scope.owner)].kind == .agent)
        }
        let bot = try #require(registryScopes.first { CompileCase.text(table, table.actors[Int($0.owner)].first)
                == "example-bot"
        })
        #expect(bot.preset == .assistantBot && bot.onNew == .hold)
        let other = try #require(registryScopes.first { CompileCase.text(table, table.actors[Int($0.owner)].first)
                == "other-agent"
        })
        #expect(other.preset == .modelOnly && other.onNew == .stop)
        // No scope names the app's registry key, and the app's signature has only the person's scope.
        #expect(!table.strings.contains { $0.kind == .agentKey && $0.bytes == Array("example-app".utf8) })
        // An agent with only a project scope still gets the registry's default.
        let projectOnly = try TableFixture.compiler.compile(CompileCase.policy(scopes: [CompileCase.scope(
            1,
            project: Fixture.project
        )]))
        #expect(projectOnly.scopes.filter(\.fromRegistry).count == 3)
        // With an empty registry, no default is made.
        let none = try PolicyCompiler(
            registry: TableFixture.emptyRegistry,
            classes: TableFixture.classes,
            suffixes: TableFixture.suffixes
        ).compile(CompileCase.policy())
        #expect(none.scopes.isEmpty)
    }

    @Test func `the agent's own model provider becomes its registry hosts, and connected services nothing`() throws {
        let entries = [ScopeEntry(.ownModelProvider), ScopeEntry(.connectedServices)]
        let agent = try TableFixture.compiler.compile(CompileCase.policy(scopes: [CompileCase.scope(
            1,
            mayReach: entries
        )]))
        #expect(Set(CompileCase.names(agent)) == ["api.model.example", "eu.api.model.example"])
        #expect(agent.nameEntries.allSatisfy { $0.kind == .host })
        let app = try TableFixture.compiler.compile(CompileCase.policy(scopes: [CompileCase.scope(
            1, owner: TableFixture.appActor, mayReach: entries
        )]))
        let appScope = try #require(app.scopes.first { !$0.fromRegistry })
        #expect(appScope.lists.allSatisfy { $0 == TableCounts() })
    }

    @Test func `every entry carries its list's or rule's verdict and what it may match on`() {
        let table = TableFixture.table
        var names = 0
        var addresses = 0
        var groups = 0
        func check(_ counts: TableCounts, _ verdict: Verdict) {
            let terms = table.nameEntries[names ..< names + Int(counts.names)].map(\.terms)
                + table.addressEntries[addresses ..< addresses + Int(counts.addresses)].map(\.terms)
                + table.groupEntries[groups ..< groups + Int(counts.groups)].map(\.terms)
            for term in terms {
                #expect(term.verdict == verdict)
                #expect(term.flags & 0x0E == (verdict == .pass ? 0 : 0x0E))
            }
            names += Int(counts.names)
            addresses += Int(counts.addresses)
            groups += Int(counts.groups)
        }
        for scope in table.scopes {
            for (list, counts) in zip(ScopeList.allCases, scope.lists) {
                check(counts, list.verdict)
            }
        }
        for rule in table.rules {
            check(rule.counts, rule.verdict)
        }
        #expect(names == table.nameEntries.count && addresses == table.addressEntries.count
            && groups == table.groupEntries.count)
    }

    @Test func `rules are in the order they are applied in, never the person's`() {
        let table = TableFixture.table
        #expect(table.rules.map(\.id) == TableFixture.policy.rulesByPrecedence.map(\.id.rawValue))
    }

    @Test func `an entry listed twice is one record, and an IPv4-mapped address is its IPv4 address`() throws {
        let entries = [
            ScopeEntry(.host(Fixture.domain("a.example"))), ScopeEntry(.host(Fixture.domain("a.example"))),
            ScopeEntry(.address(Address.v6("::ffff:192.0.2.1"))), ScopeEntry(.address(Address.v4("192.0.2.1"))),
            ScopeEntry(.range(Address.range("192.0.2.1/32"))), ScopeEntry(.anywhere), ScopeEntry(.anywhere),
        ]
        let table = try TableFixture.compiler.compile(CompileCase.policy(scopes: [CompileCase.scope(
            1,
            mayReach: entries
        )]))
        let scope = try #require(table.scopes.first { !$0.fromRegistry })
        #expect(scope.lists[2] == TableCounts(names: 1, addresses: 1, groups: 1))
        #expect(table.addressEntries.first?.block.family == .ipv4)
    }

    @Test func `a category or a service is one entry, matched through the classes that hold the knowledge base`() {
        let table = TableFixture.table
        let categories = table.groupEntries.filter { $0.kind == .category }.map { CompileCase.text(table, $0.key) }
        #expect(Set(categories).isSuperset(of: ["code-hosting", "package-registries", "documentation", "file-drop"]))
        #expect(!CompileCase.names(table).contains("registry.example"))
        #expect(table.classes.count == 10)
    }

    @Test func `the classes hold exactly the knowledge base's domains, shared domains and blocks, over random ones`()
        throws
    {
        let run = FuzzRun(defaultCount: 200)
        for seed in run.seeds {
            let inputs = RandomInputs(seed: seed)
            let table = try inputs.compile()
            var compiled: Set<String> = []
            for item in table.classes {
                let service = table.services[Int(item.service)]
                let owner = CompileCase.text(table, service.key) + "/" + CompileCase.text(table, service.category)
                switch item.pattern {
                case let .name(name, shared): compiled.insert("\(owner) \(shared ? "shared" : "domain") "
                        + CompileCase.text(table, name))
                case let .block(block): compiled.insert("\(owner) block \(block)")
                }
            }
            var expected: Set<String> = []
            for service in inputs.classes.services {
                let owner = service.key.rawValue + "/" + service.category.rawValue
                service.domains.forEach { expected.insert("\(owner) domain \($0.text)") }
                service.sharedDomains.forEach { expected.insert("\(owner) shared \($0.text)") }
                service.blocks.forEach { expected.insert("\(owner) block \(TableBlock($0))") }
            }
            #expect(compiled == expected, "seed \(seed)")
            #expect(table.services.count == inputs.classes.services.count, "seed \(seed)")
        }
    }

    @Test func `a name's longest class in the table is the knowledge base's match, over random ones`() throws {
        let run = FuzzRun(defaultCount: 200)
        for seed in run.seeds {
            let inputs = RandomInputs(seed: seed)
            let table = try inputs.compile()
            var random = TableRandom(seed: seed ^ 0x5EED)
            for _ in 0 ..< 50 {
                let text = random.chance(3) ? random.pick(RandomInputs.labels) + "." + RandomInputs.name(&random)
                    : RandomInputs.name(&random)
                let name = TableFixture.observed(text)
                // The table's answer: the class name record the name is, or is under, with the most labels.
                let found = table.classes.compactMap { item -> (labels: Int, answer: String)? in
                    guard case let .name(place, shared) = item.pattern else { return nil }
                    let domain = TableFixture.observed(CompileCase.text(table, place))
                    guard name.isWithin(domain) else { return nil }
                    let key = CompileCase.text(table, table.services[Int(item.service)].key)
                    return (domain.labelCount, key + (shared ? " shared" : ""))
                }.max { $0.labels < $1.labels }
                let expected = inputs.classes.match(name)
                    .map { $0.service.key.rawValue + ($0.isShared ? " shared" : "") }
                #expect(found?.answer == expected, "seed \(seed)")
            }
        }
    }

    @Test func `with the suffix list not known, nothing is refused and a domain that lets flows through is a host`()
        throws
    {
        var digest = [UInt8](repeating: 0, count: 32)
        digest[0] = 1
        for suffixes in [PublicSuffixList.notRead, PublicSuffixList(bundled: [], sha256: digest)] {
            let compiler = PolicyCompiler(
                registry: TableFixture.registry,
                classes: TableFixture.classes,
                suffixes: suffixes
            )
            let policy = CompileCase.policy(scopes: [CompileCase.scope(
                1,
                mayReach: [ScopeEntry(.domain(Fixture.domain("co.uk"))), ScopeEntry(.domain(Fixture.domain(
                    "allowed.example"
                )))],
                never: [ScopeEntry(.domain(Fixture.domain("stopped.example")))]
            )], rules: [
                Rule(
                    id: TableFixture.ruleID(1),
                    subject: .everyone,
                    destination: ScopeEntry(.domain(Fixture.domain("noted.example"))),
                    verdict: .note
                ),
                Rule(
                    id: TableFixture.ruleID(2),
                    subject: .everyone,
                    destination: ScopeEntry(.domain(Fixture.domain("passed.example"))),
                    verdict: .pass
                ),
            ])
            let table = try compiler.compile(policy)
            #expect(table.header.suffixListNotKnown)
            let kinds = Dictionary(uniqueKeysWithValues: table.nameEntries.map { (
                CompileCase.text(table, $0.name),
                $0.kind
            ) })
            #expect(kinds["co.uk"] == .host)
            #expect(kinds["allowed.example"] == .host)
            #expect(kinds["passed.example"] == .host)
            #expect(kinds["stopped.example"] == .domain)
            #expect(kinds["noted.example"] == .domain)
        }
        let known = try TableFixture.compiler.compile(CompileCase.policy(scopes: [CompileCase.scope(1, mayReach: [
            ScopeEntry(.domain(Fixture.domain("allowed.example"))),
        ])]))
        #expect(!known.header.suffixListNotKnown)
        #expect(known.nameEntries.first?.kind == .domain)
    }

    @Test func `sessions carry their project and whether their enclosing sessions are all known`() throws {
        let table = TableFixture.table
        #expect(table.sessions.count == 3)
        let byPid = Dictionary(uniqueKeysWithValues: table.sessions.map { ($0.root.process.pid, $0) })
        let first = try #require(byPid[4242])
        #expect(first.project == Fixture.project.rawValue && !first.boundsNotFullyKnown && first.outer.isEmpty)
        let nested = try #require(byPid[77])
        #expect(nested.project == nil && nested.outer.count == 1 && !nested.boundsNotFullyKnown)
        #expect(nested.outer.first?.process.pid == 4242)
        let cut = try #require(byPid[78])
        #expect(cut.kind == .bot && cut.root.rule == .executablePath && cut.leftOut == 3 && !cut.isComplete)
        #expect(cut.boundsNotFullyKnown && cut.project == TableFixture.otherProject.rawValue)
    }

    @Test func `history is held as observed: names folded, mapped addresses as IPv4, this Mac apart`() {
        let table = TableFixture.table
        let names = table.known.compactMap { known -> String? in
            if case let .name(place) = known.destination {
                CompileCase.text(table, place)
            } else {
                nil
            }
        }
        #expect(Set(names) == ["cdn.static.example", "build_cache.example", "updates.example", "localhost"])
        let addresses = table.known.compactMap { known -> PolicyAddress? in
            if case let .address(address) = known.destination {
                address
            } else {
                nil
            }
        }
        #expect(addresses.filter { $0.family == .ipv4 }.count == 3)
        #expect(table.known.filter { $0.actor == TableLimits.wholeMac }.count == 3)
        #expect(table.usualUpload.map(\.bytes).sorted() == [250_000, 4_000_000])
        #expect(table.paused.count == 2)
    }

    // MARK: One order

    @Test func `the same policy gives the same bytes, whatever order its collections are in`() throws {
        #expect(try TableEncoder.encode(TableFixture.compiler.compile(
            TableFixture.policy, sessions: TableFixture.sessions, history: TableFixture.history
        )) == TableFixture.bytes)
        let run = FuzzRun(defaultCount: 100)
        for seed in run.seeds {
            let inputs = RandomInputs(seed: seed)
            let bytes = try TableEncoder.encode(inputs.compile())
            #expect(try TableEncoder.encode(inputs.compile()) == bytes, "seed \(seed)")
            #expect(try TableEncoder.encode(inputs.shuffled(seed: seed &+ 1).compile()) == bytes, "seed \(seed)")
        }
    }
}
