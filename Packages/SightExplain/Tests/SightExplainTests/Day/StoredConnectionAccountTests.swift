// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightExplain
@testable import SightFlows
import SightNet
import Testing

/// What a page is told of a stored connection that a program of another account on this Mac made (`../decisions.md`
/// #62 a): whose it is and its address, never a site's name. And of which it is not told that it is another's.
@Suite(.timeLimit(.minutes(20)))
struct StoredConnectionAccountTests {
    /// A source that sees every process, with the names that come with their connections.
    private static let filter = ProviderCapabilities.contentFilter(watchOnly: true)
    /// The same with the person's own processes alone in its scope.
    private static let ownFilter = {
        var own = filter
        own.scope = .sameUser
        return own
    }()

    private static let root = SessionRoot(
        process: ProcessKey(pid: 4000, startMicroseconds: 1_796_760_000_000_000),
        agent: AgentKey(rawValue: "example-agent"),
        rule: .codeSignature
    )
    private static let address = Destination.Naming.address(.ipv4(203, 0, 113, 7), nameUnknown: .notReported)

    /// The names a connection to an address can have with it, and none.
    private static let names: [FlowFact<ObservedHostName>] = [
        named("host.example", .flow), named("api.code.example", .flow), named("host.example", .dnsAnswer),
        named("api.code.example", .tlsClientHello), .unknown(.notReported),
    ]

    private static func named(_ name: String, _ source: NameSource) -> FlowFact<ObservedHostName> {
        .known(ObservedHostName(name: ObservedString(name), source: source))
    }

    /// The page of a day in which one program after the other connected, read through 100.
    private static func page(
        _ connections: [(MadeDay.Maker, MadeFacts)],
        by source: ProviderCapabilities = filter,
        _ change: (inout MadeDay) throws -> Void = { _ in }
    ) async throws -> DayPage {
        var day = MadeDay()
        let run = try day.open(source, at: 0)
        for (index, (maker, facts)) in connections.enumerated() {
            try day.add(index + 1, by: maker, to: facts, in: run, at: Double(10 + index))
        }
        try change(&day)
        try day.read(run, through: 100)
        var page = try DayPage(over: DayStore(day), names: .made(services: KnowledgeFixture.read()))
        try await page.read(at: 100)
        return page
    }

    private static func told(
        _ maker: MadeDay.Maker,
        _ facts: MadeFacts,
        by source: ProviderCapabilities = filter
    ) async throws -> ConnectionActivity {
        let page = try await page([(maker, facts)], by: source)
        #expect(page.latest?.unreadable == 0, "it is told, and not counted among those that could not be read")
        return try #require(page.records.last)
    }

    // MARK: - Whose it is

    /// A source that reads the connections of the person's own processes alone has none of anybody else's. A process
    /// that runs as another user later, as `sudo` does, was the person's when its connection was read.
    @Test(arguments: [filter, ownFilter, .sampling], [
        .known(.another), .known(.person), .unknown(.notCovered), .unknown(.notReported),
    ] as [FlowFact<FlowAccount>])
    func `it is another's only where a source of every process says so`(
        source: ProviderCapabilities,
        stored: FlowFact<FlowAccount>
    ) async throws {
        let isAnothers = source == Self.filter && stored == .known(.another)
        for maker in [MadeDay.Maker.program(1), .mail(webView: false), .agent(Self.root)] {
            let record = try await Self.told(maker, MadeFacts(account: stored), by: source)
            #expect(record.subject.account == (isAnothers ? .another : .person), "\(maker)")
        }
    }

    // MARK: - No site name

    /// The store ought to have no name of it. One that it has all the same is not told, and costs the connection
    /// nothing: neither its place on the page nor its count.
    @Test(arguments: names, [MadeDay.Maker.program(1), .mail(webView: false), .agent(root)])
    func `another's connection has its address and no name`(
        name: FlowFact<ObservedHostName>,
        maker: MadeDay.Maker
    ) async throws {
        let record = try await Self.told(maker, MadeFacts(hostName: name, account: .known(.another)))
        #expect(record.destination.naming == Self.address)
        #expect(record.destination.claim == nil)
        #expect(record.remote == .known(Endpoint(address: .ipv4(203, 0, 113, 7), port: 443)))
        #expect(record.bytes == .known(ByteCounts(sent: 0, received: 0)))

        // The person's own has the name it came with, or its service's.
        let own = try await Self.told(maker, MadeFacts(hostName: name))
        #expect(own.destination.namesNoSite == !name.isKnown)
    }

    @Test func `another's connection inside this Mac has its port and no name`() async throws {
        var facts = MadeFacts.thisMac(port: 8080)
        facts.hostName = Self.named("host.example", .tlsClientHello)
        #expect(try await Self.told(.program(1), facts).destination.claim != nil)
        facts.account = .known(.another)
        let record = try await Self.told(.program(1), facts)
        #expect(record.destination.naming == .thisMac(name: nil, port: .known(8080)))
        #expect(record.destination.claim == nil)
    }

    /// Nothing is said of what another account's programs are, a browser included, nor of a session that would be
    /// treated as one. The place goes first and its name with it, also where the store has both still.
    @Test(arguments: [
        (MadeDay.Maker.browser, Destination.ofBrowser), (.browsersAgent(root), .ofBrowsersSession),
    ], [MadeFacts.notKept, MadeFacts(hostName: named("host.example", .flow))])
    func `another's connection with no place kept is not said to be a browser's`(
        made: (by: MadeDay.Maker, own: Destination),
        facts: MadeFacts
    ) async throws {
        #expect(try await Self.told(made.by, facts).destination == made.own)
        var facts = facts
        facts.account = .known(.another)
        let record = try await Self.told(made.by, facts)
        #expect(record.destination == .notKept && record.subject.account == .another)
        #expect(!record.remote.isKnown && !record.firstContact.forActor.isKnown)
    }

    // MARK: - On the pages

    /// One program that both accounts run, at one place, is two on every page: nothing of the other's is in the
    /// person's.
    @Test func `the person's and another's stay apart, by the same program at the same place`() async throws {
        let own = MadeFacts(bytes: .known(ByteCounts(sent: 100, received: 10)))
        var others = own
        (others.hostName, others.account) = (Self.named("host.example", .flow), .known(.another))
        let page = try await Self.page([(.program(1), own), (.program(1), others)]) { day in
            for number in [1, 2] {
                try day.change(number) { try $0.with(lastSeen: Clock.at(50)) }
            }
        }
        #expect(page.latest?.unreadable == 0)
        let ledger = page.ledger(at: 100)
        #expect(ledger.entries.map(\.account) == [.person, .another])
        #expect(ledger.entries.map(\.connections.number) == [1, 1])
        #expect(ledger.entries.map { $0.kept?.hosts.named.isEmpty } == [true, true])
        #expect(ledger.bytes(of: .person).sent == ledger.bytes(of: .another).sent)
        let actors = page.actors(at: 100)
        #expect(actors.apps.map(\.subject.account) == [.person])
        #expect(actors.appsRow.map(\.subject.account) == [.person, .another])
        #expect(page.bursts.map(\.subject.account) == [.person, .another])
    }

    // MARK: - Known late

    /// It was told as the person's, with its name. The name has to go, and the only way is to begin the day again.
    @Test func `one found late to be another's loses the name it was told with`() async throws {
        var day = MadeDay()
        let run = try day.open(Self.filter, at: 0)
        let named = MadeFacts(hostName: Self.named("host.example", .flow), account: .unknown(.notReported))
        try day.add(1, to: named, in: run, at: 10)
        try day.add(2, by: .program(2), to: named, in: run, at: 20)
        try day.read(run, through: 100)
        let store = DayStore(day)
        var page = DayPage(over: store)
        try await page.read(at: 100)
        #expect(page.records(of: 1).allSatisfy { !$0.destination.namesNoSite })

        try await store.change { day in
            try day.change(1, by: .program(1), account: .known(.another))
            try day.read(run, through: 160)
        }
        try await page.read(at: 160)
        #expect(page.books == 2 && page.latest?.unreadable == 0)
        #expect(!page.records(of: 1).isEmpty)
        #expect(page.records(of: 1).allSatisfy { $0.subject.account == .another && $0.destination.namesNoSite })
        #expect(page.records(of: 2).allSatisfy { $0.subject.account == .person && !$0.destination.namesNoSite })

        // Once it is told as another's, its later changes begin nothing again.
        try await store.change { day in
            try day.change(1) { try $0.with(lastSeen: Clock.at(170)) }
            try day.read(run, through: 200)
        }
        try await page.read(at: 200)
        #expect(page.books == 2 && page.records(of: 1).last?.lastSeen == Clock.at(170))
    }
}
