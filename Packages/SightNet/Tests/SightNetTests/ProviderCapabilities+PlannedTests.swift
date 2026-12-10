// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet
import Testing

/// The capabilities table of each planned provider, as architecture §16.4 prints it.
struct PlannedCapabilitiesTests {
    /// One row of the table: what each provider knows about one fact.
    struct Row: Sendable {
        let fact: ConnectionFact
        let sampling: Coverage
        let contentFilter: Coverage
        let demo: Coverage
    }

    static let rows = [
        Row(fact: .existence, sampling: .sampled, contentFilter: .exact, demo: .exact),
        Row(fact: .process, sampling: .exact, contentFilter: .exact, demo: .exact),
        Row(fact: .remoteAddress, sampling: .exact, contentFilter: .exact, demo: .exact),
        Row(fact: .hostName, sampling: .unavailable, contentFilter: .exact, demo: .exact),
        Row(fact: .bytes, sampling: .unavailable, contentFilter: .exact, demo: .exact),
        Row(fact: .startAndEnd, sampling: .sampled, contentFilter: .exact, demo: .exact),
        Row(fact: .direction, sampling: .inferred, contentFilter: .exact, demo: .exact),
    ]

    static let planned: [ProviderCapabilities] = [
        .sampling,
        .contentFilter(watchOnly: false),
        .contentFilter(watchOnly: true),
        .demo,
    ]

    @Test func `the table has a row for every fact`() {
        #expect(Self.rows.map(\.fact) == ConnectionFact.allCases)
    }

    @Test(arguments: rows)
    func `each provider's coverage of a fact is as planned`(row: Row) {
        #expect(ProviderCapabilities.sampling.coverage(of: row.fact) == row.sampling)
        #expect(ProviderCapabilities.contentFilter(watchOnly: false).coverage(of: row.fact) == row.contentFilter)
        #expect(ProviderCapabilities.contentFilter(watchOnly: true).coverage(of: row.fact) == row.contentFilter)
        #expect(ProviderCapabilities.demo.coverage(of: row.fact) == row.demo)
    }

    // MARK: - Sampling, from spike S7

    @Test func `sampling covers the person's own processes only`() {
        #expect(ProviderCapabilities.sampling.provider == .sampling)
        #expect(ProviderCapabilities.sampling.scope == .sameUser)
    }

    @Test func `sampling has addresses without host names, and no DNS`() {
        let sampling = ProviderCapabilities.sampling
        #expect(sampling.coverage(of: .remoteAddress) == .exact)
        #expect(sampling.coverage(of: .hostName) == .unavailable)
        #expect(sampling.nameSources.isEmpty)
        #expect(!sampling.nameSources.contains(.dnsAnswer))
    }

    @Test func `sampling has no byte counts`() {
        #expect(ProviderCapabilities.sampling.coverage(of: .bytes) == .unavailable)
    }

    @Test func `sampling looks at an interval, so what it sees is sampled`() {
        let sampling = ProviderCapabilities.sampling
        #expect(sampling.interval == .seconds(5))
        #expect(sampling.coverage(of: .existence) == .sampled)
        #expect(sampling.coverage(of: .startAndEnd) == .sampled)
    }

    @Test func `sampling cannot enforce, and needs nothing from the person`() {
        #expect(!ProviderCapabilities.sampling.canEnforce)
        #expect(ProviderCapabilities.sampling.needsFromPerson.isEmpty)
    }

    // MARK: - Content filter, planned

    @Test func `the content filter is told about every process's connections as they happen`() {
        let filter = ProviderCapabilities.contentFilter(watchOnly: false)
        #expect(filter.provider == .contentFilter)
        #expect(filter.scope == .allProcesses)
        #expect(filter.interval == nil)
        #expect(filter.nameSources == [.flow, .dnsAnswer, .tlsClientHello])
    }

    @Test func `the content filter needs the person to approve the extension and allow the filter`() {
        let filter = ProviderCapabilities.contentFilter(watchOnly: false)
        #expect(filter.needsFromPerson == [.approveSystemExtension, .allowNetworkFilter])
    }

    @Test func `the content filter can enforce, except in a watch-only build`() {
        let enforcing = ProviderCapabilities.contentFilter(watchOnly: false)
        var watchOnly = ProviderCapabilities.contentFilter(watchOnly: true)
        #expect(enforcing.canEnforce)
        #expect(!watchOnly.canEnforce)
        watchOnly.canEnforce = true
        #expect(watchOnly == enforcing)
    }

    // MARK: - Demo

    @Test func `demo stands in for the whole product and needs nothing`() {
        let demo = ProviderCapabilities.demo
        #expect(demo.provider == .demo)
        #expect(demo.scope == .allProcesses)
        #expect(demo.interval == nil)
        #expect(demo.canEnforce)
        #expect(demo.needsFromPerson.isEmpty)
        #expect(demo.nameSources == Set(NameSource.allCases))
    }

    // MARK: - All of them

    @Test(arguments: ConnectionProviderID.allCases)
    func `every provider has a planned table, under its own name`(provider: ConnectionProviderID) {
        #expect(ProviderCapabilities.planned(for: provider).provider == provider)
    }

    @Test func `the planned content filter is the complete one`() {
        #expect(ProviderCapabilities.planned(for: .contentFilter) == .contentFilter(watchOnly: false))
        #expect(ProviderCapabilities.planned(for: .sampling) == .sampling)
        #expect(ProviderCapabilities.planned(for: .demo) == .demo)
    }

    @Test(arguments: planned)
    func `a provider covers host names exactly when it has a source of names`(table: ProviderCapabilities) {
        #expect((table.coverage(of: .hostName) == .unavailable) == table.nameSources.isEmpty)
    }

    @Test(arguments: planned)
    func `only a provider that needs something from the person can enforce or see every process`(
        table: ProviderCapabilities
    ) {
        guard table.provider != .demo, table.needsFromPerson.isEmpty else { return }
        #expect(!table.canEnforce)
        #expect(table.scope == .sameUser)
    }

    @Test func `no planned table guesses a count: what has not been counted is not known, never zero`() {
        // The sampler counts at its looks, and has not looked yet.
        #expect(ProviderCapabilities.sampling.unreadableProcesses == .unknown(.notReported))
        #expect(ProviderCapabilities.sampling.connectionsOverLimit == .unknown(.notReported))
        // The filter reads no process, so it has no refusals to count; it counts what it leaves out once it runs.
        for filter in [ProviderCapabilities.contentFilter(watchOnly: false), .contentFilter(watchOnly: true)] {
            #expect(filter.unreadableProcesses == .unknown(.notCovered))
            #expect(filter.connectionsOverLimit == .unknown(.notReported))
        }
        // The demo reads no process, and its whole day is far below the limit.
        #expect(ProviderCapabilities.demo.unreadableProcesses == .unknown(.notCovered))
        #expect(ProviderCapabilities.demo.connectionsOverLimit == .known(0))
    }

    @Test(arguments: planned)
    func `a planned table survives coding unchanged`(table: ProviderCapabilities) throws {
        #expect(try Coding.throughJSON(table) == table)
        #expect(try Coding.throughPropertyList(table) == table)
    }
}
