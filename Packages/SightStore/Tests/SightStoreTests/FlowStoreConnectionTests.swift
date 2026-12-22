// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightFlows
import SightNet
@testable import SightStore
import Testing

/// A connection's row: its first write, its later ones, its end, and what each refuses (store.md §15.7).
struct FlowStoreConnectionTests {
    // MARK: - The first write

    @Test func `a connection is read back with every fact it was written with`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let process = try Made.process(4242)
        var ended = try MadeFlow.exact(1, Made.agent(process: process))
        ended.lastSeen = 9
        ended.end = try FlowEnd(time: Made.time(9.5), isExact: true, isInsideGap: false)
        var bare = try MadeFlow(2, Made.attribution(of: .notKnown(.notReported), process: nil))
        bare.local = .unknown(.notReported)
        bare.direction = .unknown(.notReported)
        bare.transport = .other
        var inbound = try MadeFlow(3, Made.attribution(of: .system, process: Made.bareProcess(1)))
        inbound.direction = .known(.inbound)
        inbound.transport = .udp
        inbound.remote = .known(Endpoint(address: .ipv6(high: 0x2001_0DB8_0000_0000, low: 7), port: 65535))
        inbound.sighted = false
        let program = ObservedString("/opt/example/bin/example-tool")
        let local = try MadeFlow(4, Made.attribution(of: .program(path: program), process: process))
        let flows = [ended, bare, inbound, local]
        let runs = [fixture.exact, fixture.looks, fixture.looks, fixture.looks]

        try await fixture.store.write(FlowBatch(changes: zip(flows, runs).map { try $0.opened($1) }))

        let page = try await fixture.store.changes(after: 0, limit: 10)
        #expect(page.unreadable == 0)
        #expect(try page.records.map(\.facts) == flows.map { try $0.facts() })
        #expect(page.records.map(\.attribution) == flows.map(\.attribution))
        #expect(page.records.map(\.run) == runs)
        #expect(try page.records.map(\.destination) == flows.map { try $0.facts().destination })
        #expect(page.records.map(\.revision) == [1, 2, 3, 4])
        #expect(page.records.map { $0.sessionID == nil } == [false, true, true, true])
    }

    @Test func `a far end not kept leaves no trace of where the connection went`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let flow = try MadeFlow.exact()
        try await fixture.write(flow.opened(fixture.exact, farEndNotKept: true))
        let record = try await fixture.record(flow)
        #expect(try record.facts == flow.facts().farEndNotKept())
        #expect(record.destination == .known(.notKept))
        #expect(record.firstContact.forActor == .unknown(.notKept))
        #expect(record.firstContact.forMac == .unknown(.notKept))
        #expect(try await fixture.rows("SELECT id, first_seen, last_seen FROM destination") == [["1", "0.0", "0.0"]])
        #expect(try await fixture.rows("SELECT * FROM contact").isEmpty)

        var later = flow
        later.lastSeen = 50
        try await fixture.write(later.updated(farEndNotKept: true))
        #expect(try await fixture.rows("SELECT id, first_seen, last_seen FROM destination") == [["1", "0.0", "0.0"]])
        #expect(try await fixture.rows("SELECT * FROM contact").isEmpty)
        let held = try await fixture.contents().values.joined().joined()
        #expect(!held.contains { $0.contains("example.com") || $0.contains("cb007107") || $0.contains("c000020a") })
    }

    @Test func `a connection that is already open is refused by the tables, and a run that is not there by the store`(
    ) async throws {
        let fixture = try await FlowStoreFixture.make()
        let flow = try MadeFlow()
        try await fixture.write(flow.opened(fixture.looks))
        let again = try await fixture.refusal(of: flow.opened(fixture.looks))
        #expect(again == "UNIQUE constraint failed: flow.connection")
        let other = try MadeFlow(2).opened(FlowRunID(rawValue: 99))
        #expect(try await fixture.refusal(of: other) == "unknownRun")
    }

    // MARK: - What a run's coverage allows

    @Test func `a record outside its run's coverage is refused, at its first write and at a later one`() async throws {
        let looks: [(String, (inout MadeFlow) throws -> Void)] = [
            ("another source", { $0.source = .contentFilter }),
            ("no word on whether it is still seen", { $0.sighted = nil }),
            ("counts it cannot have", { $0.bytes = .known(ByteCounts(sent: 1, received: 1)) }),
            ("counts said to be only not reported", { $0.bytes = .unknown(.notReported) }),
            ("counts not kept", { $0.bytes = .unknown(.notKept) }),
            ("a name it cannot have", {
                $0.hostName = .known(ObservedHostName(name: ObservedString("example.com"), source: .flow))
            }),
            ("an exact end", { $0.end = try FlowEnd(time: Made.time(6), isExact: true, isInsideGap: false) }),
            ("an exact start", { $0.firstSeenIsStart = true }),
            ("a far end said not to be covered", { $0.remote = .unknown(.notCovered) }),
            ("a direction said not to be covered", { $0.direction = .unknown(.notCovered) }),
        ]
        let exact: [(String, (inout MadeFlow) throws -> Void)] = [
            ("a look", { $0.sighted = true }),
            ("counts said not to be covered", { $0.bytes = .unknown(.notCovered) }),
            ("a name said not to be covered", { $0.hostName = .unknown(.notCovered) }),
        ]
        let fixture = try await FlowStoreFixture.make()
        for (right, cases) in try [(MadeFlow(1), looks), (MadeFlow.exact(2), exact)] {
            let run = right.source == .sampling ? fixture.looks : fixture.exact
            for (name, change) in cases {
                var wrong = right
                wrong.number += 10
                try change(&wrong)
                #expect(try await fixture.refusal(of: wrong.opened(run)) == "outsideCoverage", "\(name)")
            }
            try await fixture.write(right.opened(run))
            for (name, change) in cases {
                var wrong = right
                try change(&wrong)
                #expect(try await fixture.refusal(of: wrong.updated()) == "outsideCoverage", "\(name), later")
            }
        }
        #expect(try await fixture.records().count == 2)
    }

    @Test func `a process is not known only for a reason the run gives, and a name comes only from a source it has`(
    ) async throws {
        let fixture = try await FlowStoreFixture.make()
        var flow = try MadeFlow(1, Made.attribution(of: .notKnown(.notCovered), process: nil))
        flow.process = .unknown(.notCovered)
        #expect(try await fixture.refusal(of: flow.opened(fixture.looks)) == "outsideCoverage")

        let coverage = FlowStoreFixture.exactRun.coverage
        let onlyLookups = try await fixture.store.openRun(FlowRun(
            source: .contentFilter,
            started: Made.time(0),
            streamOffset: 0,
            offsetSettled: true,
            scope: .allProcesses,
            coverage: coverage,
            nameSources: [.dnsAnswer],
            canEnforce: false
        ))
        var named = try MadeFlow.exact(2)
        #expect(try await fixture.refusal(of: named.opened(onlyLookups)) == "outsideCoverage")
        named.hostName = .known(ObservedHostName(name: ObservedString("www.example.com"), source: .dnsAnswer))
        #expect(try await fixture.refusal(of: named.opened(onlyLookups)) == nil)
    }

    // MARK: - Later writes

    @Test func `a later record writes its counts, its last sighting, its end, and nothing its first one fixed`(
    ) async throws {
        let fixture = try await FlowStoreFixture.make()
        let first = try MadeFlow.exact(1, Made.app(process: Made.process(4242)))
        try await fixture.write(first.opened(fixture.exact))

        var later = first
        later.bytes = .known(ByteCounts(sent: UInt64(Int64.max), received: 0))
        later.lastSeen = 30
        later.direction = .known(.inbound)
        later.transport = .udp
        later.firstSeen = 8
        later.firstSeenIsStart = false
        try await fixture.write(later.updated())

        var expected = first
        expected.bytes = later.bytes
        expected.lastSeen = 30
        #expect(try await fixture.record(first).facts == expected.facts())
        #expect(try await fixture.record(first).revision == 2)

        later.lastSeen = 40
        later.end = try FlowEnd(time: Made.time(40), isExact: true, isInsideGap: false)
        try await fixture.write(later.updated())
        expected.lastSeen = 40
        expected.end = later.end
        #expect(try await fixture.record(first).facts == expected.facts())
    }

    @Test func `a last sighting never goes back, and an end before it is moved to it and is no longer exact`(
    ) async throws {
        let fixture = try await FlowStoreFixture.make()
        let flow = try MadeFlow.exact()
        var seen = flow
        seen.lastSeen = 30
        try await fixture.write(flow.opened(fixture.exact), seen.updated(), flow.updated())
        #expect(try await fixture.record(flow).facts.lastSeen == Made.time(30))
        seen.lastSeen = 20
        seen.end = try FlowEnd(time: Made.time(25), isExact: true, isInsideGap: false)
        try await fixture.write(seen.updated())
        let facts = try await fixture.record(flow).facts
        #expect(facts.lastSeen == Made.time(30))
        #expect(try facts.end == FlowEnd(time: Made.time(30), isExact: false, isInsideGap: false))
    }

    @Test func `whether the looks still see a connection is written as each record says`() async throws {
        let fixture = try await FlowStoreFixture.make()
        var flow = try MadeFlow()
        try await fixture.write(flow.opened(fixture.looks))
        for sighted in [false, true] {
            flow.sighted = sighted
            try await fixture.write(flow.updated())
            #expect(try await fixture.record(flow).facts.sighted == sighted)
        }
    }

    @Test func `a record that would change either end or the host is refused`() async throws {
        let changes: [(String, (inout MadeFlow) -> Void)] = [
            ("the far end's address", { $0.remote = .known(Made.address(8)) }),
            ("the far end's port", { $0.remote = .known(Made.address(7, port: 80)) }),
            ("the far end, no longer known", { $0.remote = .unknown(.notReported) }),
            ("this Mac's end", { $0.local = .known(Endpoint(address: .ipv4(192, 0, 2, 11), port: 50000)) }),
            ("this Mac's end, no longer known", { $0.local = .unknown(.notReported) }),
            ("the host", {
                $0.hostName = .known(ObservedHostName(name: ObservedString("api.example.com"), source: .flow))
            }),
            ("where the host came from", {
                $0.hostName = .known(ObservedHostName(name: ObservedString("www.example.com"), source: .dnsAnswer))
            }),
            ("the host, no longer known", { $0.hostName = .unknown(.notReported) }),
        ]
        let fixture = try await FlowStoreFixture.make()
        let flow = try MadeFlow.exact()
        try await fixture.write(flow.opened(fixture.exact))
        for (name, change) in changes {
            var wrong = flow
            change(&wrong)
            #expect(try await fixture.refusal(of: wrong.updated()) == "farEndWouldChange", "\(name)")
        }
        #expect(try await fixture.refusal(of: flow.updated(farEndNotKept: true)) == "farEndWouldChange")

        let notKept = try MadeFlow.exact(2)
        try await fixture.write(notKept.opened(fixture.exact, farEndNotKept: true))
        #expect(try await fixture.refusal(of: notKept.updated()) == "farEndWouldChange")
        #expect(try await fixture.refusal(of: notKept.updated(farEndNotKept: true)) == nil)
    }

    @Test func `a change of a connection with no open row is refused`() async throws {
        let fixture = try await FlowStoreFixture.make()
        var flow = try MadeFlow()
        let final = try Made.app(process: Made.process(4242), joinFlags: .revised)
        let changes = try [flow.updated(), flow.endedInsideGap(from: 10, to: 20), flow.revised(final)]
        for change in changes {
            #expect(try await fixture.refusal(of: change) == "noOpenRow")
        }
        try await fixture.write(flow.opened(fixture.looks))
        flow.end = try FlowEnd(time: Made.time(6), isExact: false, isInsideGap: false)
        try await fixture.write(flow.updated())
        for change in changes {
            #expect(try await fixture.refusal(of: change) == "noOpenRow", "after its end")
        }
    }

    // MARK: - Batches

    @Test func `a batch with one refused change writes nothing and takes no revision`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let flow = try MadeFlow()
        try await fixture.write(flow.opened(fixture.looks))
        let before = try await fixture.contents()
        let gap = try #require(ObservationGap(from: Made.time(1), to: Made.time(2), reason: .fellBehind))
        let batch = try FlowBatch(
            sessions: [MadeSession().session()],
            changes: [MadeFlow.seen(2, at: 6, to: 9).opened(fixture.looks), MadeFlow(3).updated()],
            gaps: [FlowGap(source: .sampling, stream: .connections, gap: gap)]
        )
        await #expect(throws: FlowSinkError.refused) { try await fixture.store.write(batch) }
        #expect(try await fixture.contents() == before)
        await #expect(throws: FlowSinkError.refused, "the same batch is refused again") {
            try await fixture.store.write(batch)
        }
        try await fixture.write(MadeFlow(2).opened(fixture.looks))
        #expect(try await fixture.records().map(\.revision) == [1, 2])
        #expect(try await fixture.rows("SELECT next_rev FROM flow_progress") == [["3"]])
    }
}
