// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightFlows
@testable import SightStore
import Testing

/// A batch is one transaction, all or nothing (store.md §15.7).
struct FlowStoreBatchTests {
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

    /// How far a run was read is the last thing a batch writes, and what the pipeline goes on from: it is never stored
    /// without the rest, nor the rest without it.
    @Test func `a batch whose last part is refused keeps none of the parts before it`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.write(MadeFlow().opened(fixture.looks))
        let before = try await fixture.contents()
        await #expect(throws: FlowSinkError.refused) {
            try await fixture.store.write(Self.batch(fixture, progressOf: FlowRunID(rawValue: 99)))
        }
        #expect(try await fixture.contents() == before)
        try await fixture.store.write(Self.batch(fixture, progressOf: fixture.looks))
        let after = try await fixture.contents()
        for table in ["flow_run", "session", "flow", "process", "flow_gap", "flow_coverage", "flow_progress"] {
            #expect(after[table] != before[table], "\(table) was the batch's to change")
        }
    }

    /// A batch with something for every table.
    private static func batch(_ fixture: FlowStoreFixture, progressOf run: FlowRunID) throws -> FlowBatch {
        let none = try CountReading(latest: .known(0), maximum: 0)
        let gap = try #require(ObservationGap(from: Made.time(1), to: Made.time(2), reason: .fellBehind))
        return try FlowBatch(
            runs: [FlowRunProgress(
                run: run,
                of: FlowStoreFixture.looksRun,
                readThrough: Made.time(9),
                latestLook: nil,
                ended: nil
            )],
            sessions: [MadeSession().session()],
            changes: [MadeFlow.seen(2, at: 6, to: 9).opened(fixture.looks), MadeFlow().updated()],
            exits: [FlowProcessExit(process: Made.processKey(4242), time: Made.time(8), isExact: true)],
            gaps: [FlowGap(source: .sampling, stream: .connections, gap: gap)],
            coverage: [CoverageReading(
                run: fixture.looks,
                minute: Made.minute,
                interval: .seconds(5),
                state: .looking,
                unreadable: none,
                overLimit: none,
                processesOverLimit: .known(0)
            )]
        )
    }
}
