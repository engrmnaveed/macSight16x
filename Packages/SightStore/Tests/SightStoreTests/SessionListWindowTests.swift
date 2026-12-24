// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightFlows
import SightNet
@testable import SightStore
import Testing

/// An agent's program joins the list of browsers while its session goes on: the pipeline's own tasks, a real session
/// engine and the real store. Whenever that is, none of the database's files says where the session connected, and the
/// other agent's connection keeps its far end (store.md §15.8 and §15.9).
@Suite(.timeLimit(.minutes(10)))
struct SessionListWindowTests {
    /// How far the session's connections are when the list grows.
    enum Window: CaseIterable {
        /// Nobody has said yet whose they are.
        case notAnswered
        /// They wait to be written.
        case waiting
        case stored, storedEnded
    }

    /// The pipeline over a store, with one connection of each process that connects for the browser's session, and one
    /// of the other session.
    private struct Scene {
        let flows: FlowsDatabase
        let store: FlowStore
        let stage: PipelineStage
        let life: ListedLife
        private(set) var ofBrowser: [PipelineFlow] = []
        private(set) var other: [PipelineFlow] = []

        init(_ kind: ListedLife.Kind) async throws {
            flows = try await FlowsDatabase.make(withGraph: false)
            store = FlowStore(database: flows.database, clock: HandClock())
            stage = PipelineStage(over: store, in: flows, browsers: ListedLife.list)
            life = try ListedLife(kind)
            try await stage.start()
            // Right after a commit, with nearly fifteen seconds to the next.
            let stage = stage
            try await stage.pass(20, until: "A commit is past") { stage.now > 15.5 }
        }

        /// Every process of the two sessions connects once more.
        mutating func connect() {
            let now = stage.now
            for process in life.browsers {
                let number = 1 + ofBrowser.count
                ofBrowser.append(PipelineFlow(number, of: process, at: now, host: PipelineFlow.browsersHost))
                ofBrowser.last.map { stage.send(.appeared($0.record())) }
            }
            other.append(PipelineFlow(100 + other.count, of: life.other, at: now, host: "www.example.com"))
            other.last.map { stage.send(.appeared($0.record())) }
        }

        func end() {
            for flow in ofBrowser + other {
                stage.send(.ended(flow.record(end: stage.now)))
            }
        }

        /// Waits until so many connections are stored, those that ended with their end.
        func reachStored(ended: Int = 0) async throws {
            let (store, number) = (store, ofBrowser.count + other.count)
            try await stage.pass(40, until: "They are stored") {
                let records = try await store.recordsOnceCleared() ?? []
                return records.count == number && records.count { $0.facts.end != nil } == ended
            }
        }

        /// The connections of which the store says where they went.
        func kept() async throws -> Set<ConnectionID> {
            let records = try await store.changes(after: 0, limit: 100).records
            return Set(records.filter { !$0.facts.isFarEndNotKept }.map(\.facts.connection))
        }

        /// Nothing of the browser's session is left but that it connected, and the other's is as it was.
        func expectCleared() async throws {
            #expect(try flows.copiesOfBrowsersHost() == 0)
            #expect(try await kept() == Set(other.map(\.id)))
            let places = try await flows.pool.read { connection in
                try Int.fetchOne(connection, sql: "SELECT count(*) FROM destination WHERE id <> 1")
            }
            #expect(places == other.count)
        }

        func stop() async throws {
            #expect(try await stage.stop() != .owed)
            #expect(try flows.copiesOfBrowsersHost() == 0)
            #expect(await stage.pipeline.counts.changesRefused == 0)
            #expect(await stage.pipeline.counts.writesFailed == 0)
        }
    }

    @Test(arguments: ListedLife.Kind.allCases, Window.allCases)
    func `once the list has its program, nothing says where it went`(
        kind: ListedLife.Kind,
        window: Window
    ) async throws {
        var scene = try await Scene(kind)
        let stage = scene.stage
        if window != .notAnswered {
            stage.set(scene.life.seam)
        }
        scene.connect()
        let number = scene.ofBrowser.count + 1
        switch window {
        case .notAnswered:
            try await stage.pass(3, until: "They wait for an answer") { stage.now > 17 }
            #expect(await stage.pipeline.counts.farEndsKept == FlowCounts.FarEndsKept())
        case .waiting:
            try await stage.pass(5, until: "They wait to be written") {
                await stage.pipeline.counts.farEndsKept.inSession == number
            }
            #expect(try await scene.store.changes(after: 0, limit: 10).records.isEmpty)
        case .stored, .storedEnded:
            if window == .storedEnded {
                scene.end()
            }
            try await scene.reachStored(ended: window == .storedEnded ? number : 0)
            #expect(try await scene.kept().count == number, "or the test shows nothing")
            #expect(try scene.flows.copiesOfBrowsersHost() > 0, "or the test shows nothing")
        }

        try await stage.change(to: ListedLife.longerList)
        stage.set(scene.life.seam)
        try await scene.reachStored(ended: window == .storedEnded ? number : 0)
        try await scene.expectCleared()

        // What is still told of them brings nothing back, and the next ones are left out from the start.
        scene.connect()
        scene.end()
        try await scene.reachStored(ended: 2 * number)
        try await scene.expectCleared()
        try await scene.stop()
    }

    @Test(arguments: ListedLife.Kind.allCases)
    func `a program taken off the list again gets nothing back, and is cleared again when it returns`(
        kind: ListedLife.Kind
    ) async throws {
        var scene = try await Scene(kind)
        let stage = scene.stage
        stage.set(scene.life.seam)
        scene.connect()
        try await scene.reachStored()
        try await stage.change(to: ListedLife.longerList)
        try await scene.reachStored()
        try await scene.expectCleared()

        try await stage.change(to: ListedLife.list)
        let cleared = Set(scene.ofBrowser.map(\.id))
        scene.connect()
        scene.end()
        let number = scene.ofBrowser.count + scene.other.count
        try await scene.reachStored(ended: number)
        // By that list it is no browser, so its new connections say where they went, and the old ones never do again.
        #expect(try await scene.kept() == Set((scene.ofBrowser + scene.other).map(\.id)).subtracting(cleared))
        #expect(try scene.flows.copiesOfBrowsersHost() > 0)

        try await stage.change(to: ListedLife.longerList)
        try await scene.reachStored(ended: number)
        try await scene.expectCleared()
        try await scene.stop()
    }
}
