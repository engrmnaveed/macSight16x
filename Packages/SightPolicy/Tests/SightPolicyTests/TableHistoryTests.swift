// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// History never stops a policy from compiling: what does not fit is left out in a fixed order, known destinations
/// before any usual upload, and the header says so (policy-engine §8.2).
@Suite("Policy compiler: history left out to fit")
struct TableHistoryTests {
    static let compiler = PolicyCompiler(
        registry: TableFixture.emptyRegistry,
        classes: .none,
        suffixes: TableFixture.suffixes
    )

    static func address(_ index: Int) -> InternetAddress {
        .ipv6(high: 0x2001_0DB8 << 32, low: UInt64(index))
    }

    static func agent(_ key: String) -> ActorRef {
        try! ActorRef.agent(key: AgentKey(rawValue: key))
    }

    @Test func `all agents paused, with 65,537 known destinations, compiles and carries the pause`() throws {
        var policy = CompileCase.policy()
        policy.paused.allAgents = true
        let known = Set((0 ... TableSection.knownAddresses.maximumCount)
            .map { KnownDestination.address(Self.address($0)) })
        let table = try Self.compiler.compile(
            policy,
            history: DestinationHistory(byActor: [:], onThisMac: known, usualUpload: [:])
        )
        #expect(table.header.allAgentsPaused && table.header.knownShed && !table.header.usualUploadsShed)
        #expect(table.knownAddresses.count == TableSection.knownAddresses.maximumCount)
        // The one left out is the last in order.
        #expect(table.knownAddresses.last?.address.low == UInt64(TableSection.knownAddresses.maximumCount - 1))
        #expect(try TableDecoder.decode(TableEncoder.encode(table)) == table)
    }

    /// Registrable domains of about 70 bytes each, all different.
    static func longDomains(_ count: Int) -> Set<KnownDestination> {
        Set((0 ..< count).map { index in
            let number = String(index)
            let label = String(repeating: "x", count: 62 - number.count) + number
            return KnownDestination.name(TableFixture.observed("\(label).example"))
        })
    }

    @Test func `all agents paused, with 20,000 long domains past the strings cap, compiles and carries the pause`()
        throws
    {
        var policy = CompileCase.policy()
        policy.paused.allAgents = true
        // 72 bytes of the pool each, 1.4 MB in all: past the 1 MiB the pool holds, while their 12-byte records and the
        // rest fit 4 MiB with room to spare. Only the cap on the pool leaves some out.
        let many = DestinationHistory(byActor: [:], onThisMac: Self.longDomains(20000), usualUpload: [:])
        let table = try Self.compiler.compile(policy, history: many)
        #expect(table.header.allAgentsPaused && table.header.knownShed && !table.header.usualUploadsShed)
        let pool = table.pool.strings.reduce(0) { $0 + 2 + $1.bytes.count }
        #expect(pool <= TableSection.strings.maximumCount)
        // One more domain would not have fitted.
        #expect(pool > TableSection.strings.maximumCount - 72)
        #expect(table.knownNames.count > 10000 && table.knownNames.count < 20000)
        #expect(table.encodedByteCount < TableLimits.totalBytes / 2)
        #expect(try TableDecoder.decode(TableEncoder.encode(table)) == table)
        // Short of the cap, the same history is kept whole.
        let fewer = DestinationHistory(byActor: [:], onThisMac: Self.longDomains(14000), usualUpload: [:])
        let kept = try Self.compiler.compile(policy, history: fewer)
        #expect(kept.header.allAgentsPaused && !kept.header.knownShed && kept.knownNames.count == 14000)
    }

    @Test func `more than 1,024 actors named only by history compiles, and every usual upload is kept`() throws {
        let readers = (0 ..< 1100).map { Self.agent("reader-\($0)") }
        // The uploaders sort after every reader, so only taking them first keeps their usual uploads.
        let uploaders = (0 ..< 10).map { Self.agent("uploader-\($0)") }
        var byActor: [ActorRef: Set<KnownDestination>] = [:]
        for (index, actor) in (readers + uploaders).enumerated() {
            byActor[actor] = [.address(Self.address(index))]
        }
        let usual = Dictionary(uniqueKeysWithValues: uploaders.map { ($0, UInt64(5000)) })
        var policy = CompileCase.policy(paused: [Self.agent("paused-agent")])
        policy.scopes = [CompileCase.scope(1, owner: Self.agent("scoped-agent"))]
        let table = try Self.compiler.compile(
            policy,
            history: DestinationHistory(byActor: byActor, onThisMac: [], usualUpload: usual)
        )
        #expect(table.actors.count == TableSection.actors.maximumCount)
        #expect(table.header.knownShed && !table.header.usualUploadsShed)
        #expect(table.usualUpload.count == 10)
        #expect(table.paused.count == 1)
        #expect(table.knownAddresses.count == TableSection.actors.maximumCount - 2)
        #expect(try TableDecoder.decode(TableEncoder.encode(table)) == table)
    }

    @Test func `usual uploads are left out only when they cannot fit, and the header says so`() throws {
        let uploaders = (0 ..< 1100).map { Self.agent("uploader-\($0)") }
        let usual = Dictionary(uniqueKeysWithValues: uploaders.map { ($0, UInt64(5000)) })
        let table = try Self.compiler.compile(
            CompileCase.policy(paused: [Self.agent("paused-agent")]),
            history: DestinationHistory(byActor: [:], onThisMac: [.address(Self.address(1))], usualUpload: usual)
        )
        #expect(table.header.usualUploadsShed && !table.header.knownShed)
        #expect(table.usualUpload.count == TableSection.usualUpload.maximumCount - 1)
        #expect(table.knownAddresses.count == 1)
    }

    @Test func `history is left out until the table fits 4 MiB, and no more`() throws {
        let addresses = (0 ..< 131_000).map { ScopeEntry(.address(Self.address($0))) }
        let groups = (0 ..< 30000).map { ScopeEntry(.anywhere, ports: PortRange(UInt16($0))) }
        let policy = CompileCase.policy(scopes: [CompileCase.scope(1, mayReach: addresses + groups)])
        let names = Set((0 ..< 20000).map { KnownDestination.name(TableFixture.observed("h\($0).example")) })
        let table = try Self.compiler.compile(
            policy,
            history: DestinationHistory(byActor: [Fixture.agentActor: names], onThisMac: [], usualUpload: [:])
        )
        #expect(table.header.knownShed)
        #expect(table.encodedByteCount <= TableLimits.totalBytes)
        // One more record and its name would not have fitted.
        #expect(table.encodedByteCount > TableLimits.totalBytes - (12 + 2 + 255))
        #expect(table.knownNames.count > 1000 && table.knownNames.count < 20000)
        let empty = try Self.compiler.compile(policy)
        #expect(!empty.header.knownShed && empty.knownNames.isEmpty)
    }

    @Test func `usual uploads that do not fit 4 MiB go only after every known destination, and the header says so`()
        throws
    {
        // A policy that leaves about 5,000 bytes: room for some usual uploads of new actors, never for 500.
        let addresses = (0 ..< 131_000).map { ScopeEntry(.address(Self.address($0))) }
        let room = TableLimits.totalBytes - TableLimits.firstSectionOffset - 131_000 * 28 - 5000
        let groups = (0 ..< room / 12).map { ScopeEntry(.anywhere, ports: PortRange(UInt16($0))) }
        let policy = CompileCase.policy(scopes: [CompileCase.scope(1, mayReach: addresses + groups)])
        let uploaders = (0 ..< 500).map { Self.agent("uploader-\($0)") }
        let history = DestinationHistory(
            byActor: [:],
            onThisMac: Set((0 ..< 100).map { KnownDestination.address(Self.address($0)) }),
            usualUpload: Dictionary(uniqueKeysWithValues: uploaders.map { ($0, UInt64(5000)) })
        )
        let table = try Self.compiler.compile(policy, history: history)
        #expect(table.header.knownShed && table.header.usualUploadsShed)
        #expect(table.knownAddresses.isEmpty)
        #expect(table.usualUpload.count > 10 && table.usualUpload.count < 500)
        #expect(table.encodedByteCount <= TableLimits.totalBytes)
    }

    @Test func `known records are kept by kind, then by actor with this Mac last, then by value`() {
        let first = ActorName(agent: AgentKey(rawValue: "a-agent"))
        let second = ActorName(agent: AgentKey(rawValue: "b-agent"))
        let app = ActorName(TableFixture.appActor)
        let service = KnownName.Destination.service(TableString(kind: .serviceKey, text: "example-docs"))
        let domain = KnownName.Destination.registrableDomain(TableString(name: TableFixture.observed("shop.example")))
        let host = KnownName.Destination.host(TableString(name: TableFixture.observed("localhost")))
        let low = KnownName.Destination.address(PolicyAddress(Address.v4("192.0.2.1")))
        let high = KnownName.Destination.address(PolicyAddress(Address.v4("192.0.2.2")))
        let ordered = [
            KnownName(actor: first, destination: service),
            KnownName(actor: second, destination: service),
            KnownName(actor: app, destination: service),
            KnownName(actor: nil, destination: service),
            KnownName(actor: first, destination: domain),
            KnownName(actor: nil, destination: domain),
            KnownName(actor: second, destination: host),
            KnownName(actor: first, destination: low),
            KnownName(actor: first, destination: high),
            KnownName(actor: nil, destination: low),
        ]
        var random = TableRandom(seed: 7)
        for _ in 0 ..< 20 {
            #expect(random.shuffled(ordered).sorted { $0.keptBefore($1) } == ordered)
        }
    }

    @Test func `the same history gives the same table, whatever is left out`() throws {
        let known = (0 ..< 70000).map { KnownDestination.address(Self.address($0)) }
        func history(_ order: [KnownDestination]) -> DestinationHistory {
            var mine = Set<KnownDestination>(minimumCapacity: 1)
            for item in order where item.hashValue % 13 == 0 {
                mine.insert(item)
            }
            var mac = Set<KnownDestination>(minimumCapacity: 1)
            for item in order {
                mac.insert(item)
            }
            return DestinationHistory(byActor: [Fixture.agentActor: mine], onThisMac: mac, usualUpload: [:])
        }
        let one = try Self.compiler.compile(CompileCase.policy(), history: history(known))
        let two = try Self.compiler.compile(CompileCase.policy(), history: history(known.reversed()))
        #expect(one.header.knownShed)
        #expect(TableEncoder.encode(one) == TableEncoder.encode(two))
    }

    @Test func `history is held for scored actors: registrable domains, hosts with none, mapped addresses as IPv4`() {
        let table = TableFixture.table
        func owner(_ actor: UInt32) -> String {
            actor == TableLimits.wholeMac ? "mac" : CompileCase.text(table, table.actors[Int(actor)].first)
        }
        let names = Set(table.knownNames.map { known in
            "\(owner(known.actor)) \(known.kind) \(CompileCase.text(table, known.string))"
        })
        #expect(names == [
            "example-agent service example-code-host",
            "example-agent registrableDomain static.example",
            "example-agent registrableDomain build_cache.example",
            "example-agent registrableDomain example.github.io",
            "EXAMPLETM9 registrableDomain updates.example",
            "mac service example-docs",
            "mac host localhost",
            "mac host co.uk",
            "mac registrableDomain static.example",
        ])
        let addresses = table.knownAddresses.map { "\(owner($0.actor)) \($0.address.internetAddress)" }
        #expect(addresses.count == 4)
        #expect(table.knownAddresses.filter { $0.address.family == .ipv4 }.count == 3)
        // The app with no scope is never scored: nothing of it is kept, not even its usual upload.
        #expect(!table.pool.strings.contains { $0.kind == .team && $0.bytes == Array("EXAMPLETM7".utf8) })
        #expect(table.usualUpload.map(\.bytes).sorted() == [250_000, 4_000_000])
        #expect(table.paused.count == 2)
        #expect(!table.header.knownShed && !table.header.usualUploadsShed)
    }

    @Test func `a known name is its registrable domain, or an exact host when it has none or the list is not known`()
        throws
    {
        let history = DestinationHistory(
            byActor: [:],
            onThisMac: Set(["www.cdn.example", "x.y.example.github.io", "github.io", "co.uk", "localhost"]
                .map { KnownDestination.name(TableFixture.observed($0)) }),
            usualUpload: [:]
        )
        func names(_ suffixes: PublicSuffixList) throws -> Set<String> {
            let table = try PolicyCompiler(
                registry: TableFixture.emptyRegistry,
                classes: .none,
                suffixes: suffixes
            ).compile(CompileCase.policy(), history: history)
            return Set(table.knownNames.map { "\($0.kind) \(CompileCase.text(table, $0.string))" })
        }
        #expect(try names(TableFixture.suffixes) == [
            "registrableDomain cdn.example",
            "registrableDomain example.github.io",
            "host github.io",
            "host co.uk",
            "host localhost",
        ])
        #expect(try names(.notRead) == [
            "host www.cdn.example", "host x.y.example.github.io", "host github.io", "host co.uk", "host localhost",
        ])
    }
}
