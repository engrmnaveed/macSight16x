// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightFlows
import SightNet
@testable import SightStore
import Testing

/// First contact, and when each actor and this Mac contacted a destination (store.md §15.7).
struct FlowStoreContactTests {
    private static let bothNew = [FlowFact<Bool>.known(true), .known(true)]

    private static func answers(_ record: FlowRecord) -> [FlowFact<Bool>] {
        [record.firstContact.forActor, record.firstContact.forMac]
    }

    @Test func `the first connection to a destination is new, a second is not, and another actor's is new to it alone`(
    ) async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.ageContactHistory()
        let other = try Made.app("/Applications/Other.app", process: Made.process(5000))
        let flows = try [
            MadeFlow.seen(1, at: 5), MadeFlow.seen(2, at: 6), MadeFlow.seen(3, at: 7, other),
            MadeFlow.seen(4, at: 8, to: 9, other), MadeFlow.seen(5, at: 9, to: 9),
        ]
        try await fixture.store.write(FlowBatch(changes: flows.map { try $0.opened(fixture.looks) }))
        #expect(try await fixture.records().map(Self.answers) == [
            Self.bothNew, [.known(false), .known(false)], [.known(true), .known(false)],
            Self.bothNew, [.known(true), .known(false)],
        ])
    }

    @Test func `first contact is not reported until contacts were kept for a day of observed minutes`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let notReported = [FlowFact<Bool>.unknown(.notReported), .unknown(.notReported)]
        try await fixture.write(MadeFlow.seen(1, at: 5, to: 1).opened(fixture.looks))
        try await fixture.observe(minutes: 0 ..< 1439)
        try await fixture.observe(minutes: 1439 ..< 1441, state: .switchedOff)
        try await fixture.write(MadeFlow.seen(2, at: 6, to: 2).opened(fixture.looks))
        try await fixture.observe(minutes: 1441 ..< 1442)
        try await fixture.write(
            MadeFlow.seen(3, at: 7, to: 3).opened(fixture.looks),
            MadeFlow.seen(4, at: 8, to: 1).opened(fixture.looks)
        )
        #expect(try await fixture.records().map(Self.answers) == [
            notReported, notReported, Self.bothNew, [.known(false), .known(false)],
        ])
    }

    /// A minute counts when a provider was looking for the whole of it.
    @Test func `a minute a gap on the connection stream reaches into is not a day's observed minute`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.observe(minutes: 0 ..< 1440)
        func gap(
            _ from: Double, _ to: Double, _ stream: FlowStream, _ source: ConnectionProviderID,
            _ reason: GapReason = .fellBehind
        ) throws -> FlowGap {
            let gap = try #require(ObservationGap(from: Made.time(from), to: Made.time(to), reason: reason))
            return try FlowGap(source: source, stream: stream, gap: gap)
        }
        func historyIsOldEnough() async throws -> Bool {
            try await fixture.flows.pool.write { connection in
                var writer = try FlowWriter(connection, memory: FlowMemory(browsers: Made.list([])))
                return try writer.contactHistoryIsOldEnough()
            }
        }
        try await fixture.store.write(FlowBatch(gaps: [
            gap(30, 35, .processes, .sampling), gap(30, 35, .connections, .contentFilter),
            gap(30, 35, .processes, .sampling, .watchLimited), gap(30, 35, .processes, .contentFilter, .lookLimited),
        ]))
        #expect(try await historyIsOldEnough())
        try await fixture.store.write(FlowBatch(gaps: [gap(119, 120, .connections, .sampling)]))
        #expect(try await !historyIsOldEnough())
        try await fixture.observe(minutes: 1440 ..< 1441)
        #expect(try await historyIsOldEnough(), "only the one minute was lost")
        // Looks that left programs unread did not see everybody's contacts, though they went on.
        try await fixture.store.write(FlowBatch(gaps: [gap(239, 300, .processes, .sampling, .lookLimited)]))
        try await fixture.observe(minutes: 1441 ..< 1442)
        #expect(try await !historyIsOldEnough())
        try await fixture.observe(minutes: 1442 ..< 1443)
        #expect(try await historyIsOldEnough(), "two minutes were lost: the gap reaches into both")
    }

    /// A gap that hides nothing from the provider that looks, what became of its row, and whether it may then have
    /// hidden a minute of the connections: a code that cannot be read could be any.
    struct DamagedGap: CustomTestStringConvertible, Sendable {
        let source: ConnectionProviderID
        let stream: FlowStream
        let testDescription: String
        let mayHide: Bool

        init(_ source: ConnectionProviderID, _ stream: FlowStream, _ change: String, mayHide: Bool = true) {
            (self.source, self.stream, self.mayHide) = (source, stream, mayHide)
            testDescription = "UPDATE flow_gap SET \(change)"
        }
    }

    static let damagedGaps = [2, 99, -1].map { DamagedGap(.sampling, .processes, "stream = \($0)") } + [
        // 2 is demo mode's, which the store never writes.
        DamagedGap(.contentFilter, .connections, "source = 2"),
        DamagedGap(.contentFilter, .connections, "source = 7"),
        DamagedGap(.contentFilter, .processes, "source = 7, stream = 2"),
        DamagedGap(.contentFilter, .processes, "source = 7", mayHide: false),
        DamagedGap(.contentFilter, .connections, "stream = 2", mayHide: false),
        // 7 is the one reason for which connections go unread in a gap of the process stream.
        DamagedGap(.contentFilter, .processes, "source = 7, reason = 7"),
        DamagedGap(.sampling, .processes, "reason = 12"),
        DamagedGap(.contentFilter, .processes, "reason = 12", mayHide: false),
    ]

    @Test(arguments: damagedGaps)
    func `nothing is new while a gap that cannot be read may have hidden a minute`(damaged: DamagedGap) async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.observe(minutes: 0 ..< 1440)
        let gap = try #require(ObservationGap(from: Made.time(30), to: Made.time(35), reason: .fellBehind))
        try await fixture.store.write(FlowBatch(gaps: [
            FlowGap(source: damaged.source, stream: damaged.stream, gap: gap),
        ]))
        try await fixture.damage(damaged.testDescription)
        try await fixture.write(MadeFlow.seen(1, at: 5, to: 1).opened(fixture.looks))
        let notReported = [FlowFact<Bool>.unknown(.notReported), .unknown(.notReported)]
        #expect(try await fixture.records().map(Self.answers) == [damaged.mayHide ? notReported : Self.bothNew])
        try await fixture.observe(minutes: 1440 ..< 1441)
        try await fixture.write(MadeFlow.seen(2, at: 6, to: 2).opened(fixture.looks))
        #expect(try await Self.answers(fixture.record(MadeFlow(2))) == Self.bothNew, "only the one minute was lost")
    }

    /// A run finds its gaps by its provider. Of one whose provider cannot be read nobody can say what it missed.
    @Test(arguments: [2, 7])
    func `the minutes of a run whose provider cannot be read are not observed`(source: Int) async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.observe(minutes: 0 ..< 1440)
        try await fixture.damage("UPDATE flow_run SET source = \(source) WHERE id = \(fixture.looks.rawValue)")
        try await fixture.write(MadeFlow.exact().opened(fixture.exact))
        #expect(try await Self.answers(fixture.record(MadeFlow())) == [.unknown(.notReported), .unknown(.notReported)])
    }

    @Test func `two runs of one minute are one observed minute`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.observe(minutes: 0 ..< 1000)
        let none = try CountReading(latest: .known(0), maximum: 0)
        try await fixture.store.write(FlowBatch(coverage: (0 ..< 1000).map {
            try CoverageReading(
                run: fixture.exact,
                minute: Made.minute + $0 * 60,
                interval: nil,
                state: .looking,
                unreadable: none,
                overLimit: none,
                processesOverLimit: .known(0)
            )
        }))
        try await fixture.write(MadeFlow().opened(fixture.looks))
        #expect(try await Self.answers(fixture.record(MadeFlow())) == [.unknown(.notReported), .unknown(.notReported)])
    }

    @Test func `a far end that is not known has no first contact, for its own reason, and no contact`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.ageContactHistory()
        var flow = try MadeFlow()
        flow.remote = .unknown(.notReported)
        try await fixture.write(flow.opened(fixture.looks))
        let record = try await fixture.record(flow)
        #expect(record.destination == .unknown(.notReported))
        #expect(Self.answers(record) == [.unknown(.notReported), .unknown(.notReported)])
        #expect(try await fixture.rows("SELECT * FROM contact").isEmpty)
        #expect(try await fixture.rows("SELECT id FROM destination") == [["1"]])
    }

    @Test func `a browser's connection does not make a destination known to this Mac`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.ageContactHistory()
        let other = try Made.app("/Applications/Other.app", process: Made.process(5000))
        try await fixture.write(
            MadeFlow.seen(1, at: 5, to: 7).opened(fixture.looks, farEndNotKept: true),
            MadeFlow.seen(2, at: 6, to: 7, other).opened(fixture.looks)
        )
        #expect(try await Self.answers(fixture.record(MadeFlow(2))) == Self.bothNew)
    }

    @Test func `first and last contact widen, whatever order connections come in`() async throws {
        let fixture = try await FlowStoreFixture.make()
        var long = try MadeFlow.seen(1, at: 20)
        try await fixture.write(long.opened(fixture.looks), MadeFlow.seen(2, at: 10).opened(fixture.looks))
        let times = "SELECT first_seen, last_seen FROM "
        for table in ["contact", "actor", "destination WHERE id > 1"] {
            #expect(try await fixture.rows(times + table) == [["10.0", "20.0"]], "\(table)")
        }
        long.lastSeen = 300
        try await fixture.write(long.updated())
        for table in ["contact", "actor", "destination WHERE id > 1"] {
            #expect(try await fixture.rows(times + table) == [["10.0", "300.0"]], "\(table)")
        }
    }

    @Test func `a first contact stays as first worked out when a later record comes`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.ageContactHistory()
        var flow = try MadeFlow()
        try await fixture.write(flow.opened(fixture.looks))
        flow.lastSeen = 10
        try await fixture.write(flow.updated())
        #expect(try await Self.answers(fixture.record(flow)) == Self.bothNew)
    }
}
