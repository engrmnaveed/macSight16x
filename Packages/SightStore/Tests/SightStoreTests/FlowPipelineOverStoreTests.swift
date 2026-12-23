// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightFlows
import SightNet
@testable import SightStore
import Testing

/// The pipeline's own tasks over the real store: where a browser went is in none of its files once Sight has quit,
/// though its program was first taken for another (store.md §15.9).
@Suite(.timeLimit(.minutes(1)))
struct FlowPipelineOverStoreTests {
    /// Where the connection is when the signature shows whose it is.
    enum Place: CaseIterable {
        case waitingOpen, waitingEnded, storedOpen, storedEnded
    }

    @Test(arguments: Place.allCases)
    func `a renamed copy of a browser leaves nothing of where it went`(place: Place) async throws {
        let flows = try await FlowsDatabase.make(withGraph: false)
        let store = FlowStore(database: flows.database, clock: HandClock())
        let stage = PipelineStage(over: store)
        stage.set(.renamed(20))
        try await stage.start()

        // Handed over on an answer without a signature, right after a commit, with nearly fifteen seconds to the next.
        try await stage.pass(20, until: "A commit is past") { stage.now > 15.5 }
        let flow = PipelineFlow(1, .renamed(20), at: stage.now, host: PipelineFlow.browsersHost)
        stage.send(.appeared(flow.record()))
        try await stage.pass(5, until: "It waits to be written") {
            await stage.pipeline.counts.farEndsKept.byPath == 1
        }
        if place == .storedOpen || place == .storedEnded {
            try await stage.pass(20, until: "It is stored") {
                try await store.changes(after: 0, limit: 10).records.count == 1
            }
            #expect(try flows.copiesOfBrowsersHost() > 0, "or the test shows nothing")
        }
        if place == .waitingEnded || place == .storedEnded {
            stage.send(.ended(flow.record(end: stage.now)))
            try await stage.reach("Its end was read") { await stage.pipeline.core.open.flows.isEmpty }
        }

        stage.set(.renamed(20, signedAt: 0))
        try await stage.pass(6, until: "Its signature was read") {
            await stage.pipeline.counts.revisions == 1
        }
        let isStored = place == .storedOpen || place == .storedEnded
        #expect(await stage.pipeline.stop() == (isStored ? .done : .notOwed))
        #expect(try flows.copiesOfBrowsersHost() == 0)
        let records = try await store.changes(after: 0, limit: 10).records
        #expect(records.map(\.facts.isFarEndNotKept) == [true])
        #expect(records.map { $0.facts.end != nil } == [place == .waitingEnded || place == .storedEnded])
        let counts = await stage.pipeline.counts
        #expect(counts.farEndsTakenBack.beforeStored == (isStored ? 0 : 1))
        #expect(counts.farEndsTakenBack.afterStored == (isStored ? 1 : 0))
        #expect(counts.farEndsUnsettled == FlowCounts.FarEndsUnsettled())
        #expect(counts.changesRefused == 0)
        #expect(counts.writesFailed == 0)
    }
}
