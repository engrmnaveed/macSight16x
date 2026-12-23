// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// A name on a domain the knowledge base says many customers share is held as the exact host, never as a record of the
/// registrable domain, which would let one customer's page stand for the provider and for every other customer
/// (policy-engine §8.2, §8.7).
@Suite("Policy compiler: history on a shared domain")
struct TableHistorySharedDomainTests {
    typealias Case = SignalCase
    typealias Record = TableReference.KnownRecord

    /// Two providers: one whose registrable domain is itself shared, and one that shares a domain beneath its own.
    static let classes = try! DestinationClasses(identity: TableFixture.identity, services: [
        TableFixture.service("pages", "web-hosting", domains: ["pages-host.example"], shared: ["pages.example"]),
        TableFixture.service("host", "web-hosting", domains: [], shared: ["shared.host.example"]),
    ])

    static func table(
        _ names: [String],
        classes: DestinationClasses = classes,
        suffixes: PublicSuffixList = TableFixture.suffixes
    ) throws -> DecisionTable {
        let known = Set(names.map { KnownDestination.name(TableFixture.observed($0)) })
        return try PolicyCompiler(registry: TableFixture.registry, classes: classes, suffixes: suffixes).compile(
            CompileCase.policy(),
            history: DestinationHistory(byActor: [Fixture.agentActor: known], onThisMac: known, usualUpload: [:])
        )
    }

    static func records(_ table: DecisionTable) -> [Set<Record>] {
        let reference = TableReference(table)
        return [reference.knownRecords(of: Fixture.agentActor), reference.knownRecords(of: nil)]
    }

    /// Whether a name is new for the agent and for this Mac once the others were reached.
    static func newness(_ name: String, after reached: [String]) throws -> [Newness] {
        let signals = try Case.signals(Fixture.named(name), in: table(reached))
        return [signals.newForActor, signals.newForMac]
    }

    // MARK: What is held

    @Test func `a name that is a shared domain or is under one is held as the exact host`() throws {
        let names = [
            "someone.pages.example", "a.b.pages.example", "pages.example", "x.shared.host.example",
            "shared.host.example",
        ]
        let expected = Set(names.map { Record(kind: .host, text: $0) })
        #expect(try Self.records(Self.table(names)) == [expected, expected])
    }

    @Test func `a name beside a shared domain, or with none in its registrable domain, stays that domain`() throws {
        // `www.host.example` is the provider's own; `notpages.example` only ends in the same letters.
        let held = try Self.records(Self.table(["www.host.example", "a.notpages.example", "www.cdn.example"]))
        let domains = ["host.example", "notpages.example", "cdn.example"]
        let expected = Set(domains.map { Record(kind: .registrableDomain, text: $0) })
        #expect(held == [expected, expected])
    }

    @Test func `a shared domain above the registrable domain changes nothing`() throws {
        // `github.io` is a public suffix, so each customer has a registrable domain, which is only its own.
        let classes = try DestinationClasses(identity: TableFixture.identity, services: [
            TableFixture.service("code", "code-hosting", domains: ["code.example"], shared: ["github.io"]),
        ])
        let held = try Self.records(Self.table(["a.someone.github.io"], classes: classes))
        let expected: Set = [Record(kind: .registrableDomain, text: "someone.github.io")]
        #expect(held == [expected, expected])
    }

    // MARK: What it means

    @Test(arguments: ["pages.example", "shared.host.example"])
    func `one customer's page is reached again as itself, and stands for no other name`(_ shared: String) throws {
        let page = "someone.\(shared)"
        #expect(try Self.newness(page, after: [page]) == [.notNew, .notNew])
        // The provider's own names, another customer's, and one beneath the page, which is a record of its own.
        for other in ["admin.\(shared)", shared, "another.\(shared)", "a.\(page)", "host.example", "www.host.example"] {
            #expect(try Self.newness(other, after: [page]) == [.new, .new], "\(other)")
        }
    }

    /// The one test of the evaluator's own guard against walking past a shared domain. The comparisons over random
    /// tables no longer meet the case, since the compiler keeps a page on a shared domain as the exact host.
    @Test func `the provider's own domain reached stands for no customer's page`() throws {
        #expect(try Self.newness("api.host.example", after: ["www.host.example"]) == [.notNew, .notNew])
        #expect(try Self.newness("x.shared.host.example", after: ["www.host.example"]) == [.new, .new])
    }

    // MARK: Over random inputs

    /// The record a name gave before shared domains counted: its registrable domain, or itself where it has none or
    /// has a public suffix beneath it.
    static func recordBySuffixAlone(_ name: HostName, _ text: String) -> Record {
        let list = TableFixture.suffixes
        guard case let .domain(domain) = list.registrableDomain(of: name, in: .icannAndPrivate),
              list.publicSuffix(beneath: domain) == .absent
        else { return Record(kind: .host, text: text) }
        let labels = text.split(separator: ".").suffix(domain.labelCount)
        return Record(kind: .registrableDomain, text: labels.joined(separator: "."))
    }

    @Test func `only names on a shared domain compile otherwise than by the suffix list alone`() throws {
        var onShared = 0
        var others = 0
        for seed in FuzzRun(defaultCount: 300).seeds {
            var random = TableRandom(seed: seed ^ 0x5A4E_D001)
            let classes = RandomInputs.classes(&random)
            let shared = classes.services.flatMap(\.sharedDomains).map(\.text)
            var name = RandomInputs.name(&random)
            if !shared.isEmpty, random.chance(2) {
                name = random.pick(["", "a.", "x1.b."]) + random.pick(shared)
            }
            let bySuffix = Self.recordBySuffixAlone(TableFixture.observed(name), name)
            // Every name drawn has a registrable domain of two labels, so a shared domain is never above it.
            let isOnShared = shared.contains { name == $0 || name.hasSuffix(".\($0)") }
            let expected: Set = [isOnShared ? Record(kind: .host, text: name) : bySuffix]
            #expect(try Self.records(Self.table([name], classes: classes)) == [expected, expected], "seed \(seed)")
            if isOnShared {
                onShared += 1
            } else {
                others += 1
            }
        }
        guard onShared + others >= 300 else { return }
        #expect(onShared > 10 && others > 100, "\(onShared) and \(others)")
    }
}
