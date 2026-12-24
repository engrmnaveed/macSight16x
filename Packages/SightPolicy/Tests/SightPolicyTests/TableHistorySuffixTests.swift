// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// A registrable domain with a public suffix beneath it is held as the exact host, never as a record that covers every
/// name under it (policy-engine §8.2, §8.7; M3-20). The names are the bundled public suffix list's own published rules.
@Suite("Policy compiler: history under a nested public suffix")
struct TableHistorySuffixTests {
    static let compiler = TableHistoryTests.compiler
    static let actor = Fixture.agentActor

    /// The history's records for names reached by the agent and, separately, by this Mac.
    struct Held {
        let agent: Set<TableReference.KnownRecord>
        let mac: Set<TableReference.KnownRecord>
        let table: DecisionTable
    }

    static func held(_ names: [String]) throws -> Held {
        let known = Set(names.map { KnownDestination.name(TableFixture.observed($0)) })
        let table = try compiler.compile(
            CompileCase.policy(),
            history: DestinationHistory(byActor: [actor: known], onThisMac: known, usualUpload: [:])
        )
        let reference = TableReference(table)
        return Held(agent: reference.knownRecords(of: actor), mac: reference.knownRecords(of: nil), table: table)
    }

    static func records(_ kind: TableKnownName.Kind, _ names: [String]) -> Set<TableReference.KnownRecord> {
        Set(names.map { TableReference.KnownRecord(kind: kind, text: $0) })
    }

    // MARK: (a) and (b): which kind

    @Test func `a name whose registrable domain has a suffix beneath it is held as the exact host, per actor and Mac`()
        throws
    {
        let names = ["sts.amazonaws.com", "www.fastly.net", "kawasaki.jp", "amazonaws.com"]
        let held = try Self.held(names)
        let expected = Self.records(.host, ["sts.amazonaws.com", "www.fastly.net", "kawasaki.jp", "amazonaws.com"])
        #expect(held.agent.filter { $0.kind == .host }.isSuperset(of: expected))
        #expect(held.mac.filter { $0.kind == .host }.isSuperset(of: expected))
        #expect(!held.agent.contains { $0.kind == .registrableDomain && $0.text.hasSuffix("amazonaws.com") })
        #expect(!held.mac.contains { $0.kind == .registrableDomain && $0.text.hasSuffix("amazonaws.com") })
        #expect(!held.agent.contains { $0.kind == .registrableDomain && $0.text == "fastly.net" })
        #expect(!held.mac.contains { $0.kind == .registrableDomain && $0.text == "fastly.net" })
        #expect(!held.mac.contains { $0.kind == .registrableDomain && $0.text == "kawasaki.jp" })
    }

    @Test func `a name with no suffix beneath its registrable domain stays a registrable domain`() throws {
        // `www.city.kawasaki.jp` is under the exception to `*.kawasaki.jp`: `city.kawasaki.jp` is a customer's own
        // domain with nothing beneath it. `foo.github.io` is under the private suffix `github.io`, and a name under
        // `s3.amazonaws.com` is the customer's own, with nothing beneath it.
        let held = try Self.held([
            "www.city.kawasaki.jp", "a.b.foo.github.io", "www.cdn.example", "x.y.s3.amazonaws.com",
        ])
        let expected = Self.records(
            .registrableDomain,
            ["city.kawasaki.jp", "foo.github.io", "cdn.example", "y.s3.amazonaws.com"]
        )
        #expect(held.agent == expected)
        #expect(held.mac == expected)
    }

    // MARK: (c): capitals, a final dot, an underscore

    @Test func `capitals and a final dot are folded before the kind is chosen`() throws {
        let held = try Self.held(["Console.AmazonAWS.com.", "_dmarc.AMAZONAWS.COM", "WWW.Fastly.NET."])
        let expected = Self.records(.host, ["console.amazonaws.com", "_dmarc.amazonaws.com", "www.fastly.net"])
        #expect(held.agent == expected)
        #expect(held.mac == expected)
    }

    // MARK: (d): the reference walk-up

    @Test func `with amazonaws dot com reached, a name under s3 or one beside it is new`() throws {
        let held = try Self.held(["amazonaws.com"])
        let reference = TableReference(held.table)
        for (records, whose) in [(held.agent, "agent"), (held.mac, "Mac")] {
            #expect(reference.knows(host: "amazonaws.com", among: records), "\(whose)")
            #expect(!reference.knows(host: "x.s3.amazonaws.com", among: records), "\(whose)")
            #expect(!reference.knows(host: "y.amazonaws.com", among: records), "\(whose)")
            #expect(!reference.knows(host: "s3.amazonaws.com", among: records), "\(whose)")
        }
    }

    @Test func `the reference reads a registrable domain as covering every name under it`() throws {
        // The walk-up itself works: `cdn.example` has nothing beneath it, so it covers what is below it, and
        // not a sibling.
        let held = try Self.held(["www.cdn.example", "sts.amazonaws.com"])
        let reference = TableReference(held.table)
        #expect(reference.knows(host: "a.b.cdn.example", among: held.agent))
        #expect(reference.knows(host: "cdn.example", among: held.agent))
        #expect(!reference.knows(host: "other.example", among: held.agent))
        // The exact host covers only itself.
        #expect(reference.knows(host: "sts.amazonaws.com", among: held.agent))
        #expect(!reference.knows(host: "a.sts.amazonaws.com", among: held.agent))
        #expect(!reference.knows(host: "amazonaws.com", among: held.agent))
    }

    // MARK: (e): the property over the bundled list's rules

    /// The bundled list's ASCII rules, as names that are host names: a rule's own name, and for a wildcard its base and
    /// one name under it, with the rule's leading `!` and `*.` taken off.
    static let ruleNames: [String] = {
        let root = URL(filePath: #filePath)
            .deletingLastPathComponent() // SightPolicyTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // SightPolicy
            .deletingLastPathComponent() // Packages
            .deletingLastPathComponent()
        let path = "Resources/Registry/public_suffix_list.dat"
        var text = ""
        do {
            text = try String(contentsOf: root.appending(path: path), encoding: .utf8)
        } catch {
            Issue.record(error, "\(path) could not be read")
        }
        var names: Set<String> = []
        for line in text.split(whereSeparator: \.isNewline) {
            guard !line.hasPrefix("//"), let rule = line.split(separator: " ").first else { continue }
            var name = Substring(rule)
            if name.hasPrefix("!") {
                name.removeFirst()
            }
            let wildcard = name.hasPrefix("*.")
            if wildcard {
                name.removeFirst(2)
            }
            guard HostName(ObservedString(String(name))) != nil else { continue }
            names.insert(String(name))
            if wildcard {
                names.insert("wild.\(name)")
            }
        }
        return names.sorted()
    }()

    @Test func `the bundled list gives a good number of rule names`() {
        #expect(Self.ruleNames.count > 8000)
        #expect(Self.ruleNames.contains("s3.amazonaws.com") && Self.ruleNames.contains("kawasaki.jp"))
    }

    /// Each rule's name, one or two labels before it, and every name above it of two labels or more (`amazonaws.com`
    /// above `s3.amazonaws.com`), with one label before that.
    static let propertyHosts: [String] = {
        var names: Set<String> = []
        for rule in ruleNames {
            names.formUnion([rule, "a.\(rule)", "b.a.\(rule)"])
            var above = Substring(rule)
            while let dot = above.firstIndex(of: ".") {
                above = above[above.index(after: dot)...]
                if above.contains(".") {
                    names.formUnion([String(above), "a.\(above)"])
                }
            }
        }
        return names.sorted()
    }()

    /// Every registrable-domain record the compiler makes from the hosts, in tables of 4,000 hosts each.
    static func registrableRecords(of hosts: [String]) throws -> Set<String> {
        var records: Set<String> = []
        for start in stride(from: 0, to: hosts.count, by: 4000) {
            let held = try Self.held(Array(hosts[start ..< min(start + 4000, hosts.count)]))
            #expect(held.mac == held.agent)
            #expect(held.mac.allSatisfy { $0.kind == .registrableDomain || $0.kind == .host })
            records.formUnion(held.mac.filter { $0.kind == .registrableDomain }.map(\.text))
        }
        return records
    }

    /// The names a host is under, from the host itself up to its last two labels.
    static func ancestors(of host: String) -> [String] {
        var names: [String] = []
        var name = Substring(host)
        while true {
            names.append(String(name))
            guard let dot = name.firstIndex(of: ".") else { return names }
            name = name[name.index(after: dot)...]
        }
    }

    @Test func `no registrable-domain record covers a name whose registrable domain is another`() throws {
        let hosts = Self.propertyHosts
        let records = try Self.registrableRecords(of: hosts)
        #expect(!records.isEmpty)
        var differing: [String] = []
        for host in hosts {
            guard let name = HostName(ObservedString(host)) else { continue }
            let domain = TableFixture.suffixes.registrableDomain(of: name, in: .icannAndPrivate)
            for above in Self.ancestors(of: host) where records.contains(above) {
                if domain != .domain(TableFixture.observed(above)), differing.count < 8 {
                    differing.append("\(above) above \(host)")
                }
            }
        }
        #expect(differing.isEmpty, "\(differing)")
    }

    // MARK: (f): the cap and the pause

    @Test func `all agents paused, with 65,537 hosts under amazonaws dot com, compiles and carries the pause`() throws {
        var policy = CompileCase.policy()
        policy.paused.allAgents = true
        let known = Set((0 ... TableSection.knownNames.maximumCount).map {
            KnownDestination.name(TableFixture.observed("h\($0).amazonaws.com"))
        })
        #expect(known.count == TableSection.knownNames.maximumCount + 1)
        let table = try Self.compiler.compile(
            policy,
            history: DestinationHistory(byActor: [:], onThisMac: known, usualUpload: [:])
        )
        #expect(table.header.allAgentsPaused && table.header.knownShed && !table.header.usualUploadsShed)
        #expect(!table.knownNames.isEmpty && table.knownNames.count <= TableSection.knownNames.maximumCount)
        #expect(table.knownNames.allSatisfy { $0.kind == .host })
        #expect(try TableDecoder.decode(TableEncoder.encode(table)) == table)
    }
}
