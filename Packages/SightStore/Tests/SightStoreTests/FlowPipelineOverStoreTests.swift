// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightFlows
import SightNet
@testable import SightStore
import Testing

/// The pipeline's own tasks over the real store: where a browser went is in none of its files once Sight has quit,
/// though its program was first taken for another (store.md §15.9).
/// The limit is a ceiling for a test that hangs, not a time the tests are held to: on a three-core machine a test
/// here can wait longer than a minute for a thread while the package's long tests run. The stage's waits give up a
/// little before it, and say why (`Waits`).
@Suite(.timeLimit(.minutes(25)))
struct FlowPipelineOverStoreTests {
    /// Where the connection is when the signature shows whose it is.
    enum Place: CaseIterable {
        case waitingOpen, waitingEnded, storedOpen, storedEnded
    }

    @Test(arguments: Place.allCases)
    func `a renamed copy of a browser leaves nothing of where it went`(place: Place) async throws {
        let flows = try await FlowsDatabase.make(withGraph: false)
        let store = FlowStore(database: flows.database, clock: HandClock())
        let stage = PipelineStage(over: store, in: flows)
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
        #expect(try await stage.stop() == (isStored ? .done : .notOwed))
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

    /// A write hangs. Meanwhile the browser's copy makes more short connections than are remembered once they are
    /// written, and its signature is read. What the write held is cleared as soon as it is over, with no time passing,
    /// and the others reach the store without where they went.
    @Test func `a write that hangs leaves nothing of where any of them went`() async throws {
        let flows = try await FlowsDatabase.make(withGraph: false)
        let store = FlowStore(database: flows.database, clock: HandClock())
        let held = HeldStore(store)
        let stage = PipelineStage(over: held, in: flows, limits: FlowLimits(ended: 3))
        stage.set(.renamed(20))
        try await stage.start()
        await held.holdBatch()
        let first = PipelineFlow(1, .renamed(20), at: stage.now, host: PipelineFlow.browsersHost)
        stage.send(.appeared(first.record()))
        try await stage.pass(40, until: "Its first record is being written") {
            let isOpen = await stage.pipeline.core.open[first.id] != nil
            let isWriting = await held.isWriting
            let isTaken = await stage.pipeline.core.queue.beingOpened.contains(first.id)
            return isOpen && isWriting && isTaken
        }
        let number = 20
        for index in 2 ... number {
            let flow = PipelineFlow(index, .renamed(20), at: stage.now, host: PipelineFlow.browsersHost)
            stage.send(.appeared(flow.record()))
            stage.send(.ended(flow.record(end: stage.now)))
        }
        try await stage.pass(5, until: "All are handed over") {
            await stage.pipeline.counts.farEndsKept.byPath == number
        }
        stage.set(.renamed(20, signedAt: 0))
        try await stage.pass(6, until: "The signature was read") {
            await stage.pipeline.counts.revisions == number
        }
        #expect(await held.isWriting)
        #expect(try await store.changes(after: 0, limit: 100).records.isEmpty)

        await held.release()
        try await stage.reach("What the write held is cleared, and the others are written") {
            try await store.changes(after: 0, limit: 100).records.map(\.facts.isFarEndNotKept)
                == Array(repeating: true, count: number)
        }
        #expect(try await stage.stop() == .done)
        #expect(try flows.copiesOfBrowsersHost() == 0)
        let counts = await stage.pipeline.counts
        #expect(counts.farEndsTakenBack.beforeStored == number - 1)
        #expect(counts.farEndsTakenBack.afterStored == 1)
        #expect(counts.farEndsUnsettled == FlowCounts.FarEndsUnsettled())
        #expect(counts.changesRefused == 0)
        #expect(counts.writesFailed == 0)
    }

    /// The person erases the history while connections are open and others wait to be written.
    @Test func `an erase leaves nothing from before it, and what comes after it is stored`() async throws {
        let flows = try await FlowsDatabase.make(withGraph: false)
        let store = FlowStore(database: flows.database, clock: HandClock())
        let stage = PipelineStage(over: store, in: flows)
        stage.set(.app(20))
        try await stage.start()
        let old = PipelineFlow(1, .app(20), at: stage.now, host: "www.example.org")
        stage.send(.appeared(old.record()))
        try await stage.pass(40, until: "It is stored") {
            try await store.recordsOnceCleared()?.count == 1
        }
        let waiting = PipelineFlow(2, .app(20), at: stage.now, host: "www.example.org")
        stage.send(.appeared(waiting.record()))
        try await stage.pass(5, until: "It waits to be written") {
            await stage.pipeline.core.open.flows.count == 2
        }

        let erased = stage.now
        try await stage.erase {
            let outcome = try await store.eraseActivity(at: Made.time(erased))
            #expect(outcome == .done)
        }
        try await stage.reach("Nothing is left") { try await store.recordsOnceCleared()?.isEmpty == true }

        try await stage.reach("The provider is read again") {
            await stage.pipeline.core.lanes[.contentFilter]?.phase == .live
        }
        try await stage.pass(2, until: "A second passes") { stage.now > erased + 1 }
        // The provider goes on telling of the two that were there before.
        stage.send(.ended(old.record(end: stage.now)))
        stage.send(.appeared(waiting.record()))
        let new = PipelineFlow(3, .app(20), at: stage.now, host: "www.example.org")
        stage.send(.appeared(new.record()))
        try await stage.pass(40, until: "The new one is stored") {
            try await store.recordsOnceCleared()?.isEmpty == false
        }
        #expect(try await stage.stop() == .notOwed)
        let records = try await store.changes(after: 0, limit: 10).records
        #expect(records.map(\.facts.connection) == [new.id])
        #expect(await stage.pipeline.counts.changesRefused == 0)
        #expect(await stage.pipeline.counts.writesFailed == 0)
    }
}
