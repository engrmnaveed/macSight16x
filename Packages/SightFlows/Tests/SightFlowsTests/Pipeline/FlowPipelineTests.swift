// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightFlows
import SightNet
import Synchronization
import Testing

/// The tasks around the core: they read, ask, write and wait, and never do two of the store's steps at once. Time is
/// moved by hand; every wait is for something that happens, and ends when the test is cancelled.
/// The limit is a ceiling for a test that hangs, not a time the tests are held to: on a three-core machine a test
/// here can wait longer than a minute for a thread while the package's long tests run.
@Suite(.timeLimit(.minutes(10)))
struct FlowPipelineTests {
    private static let app = MadeProcess.app(10)
    private static let browser = MadeProcess.browser(11)

    private struct EraseFailed: Error {}

    /// A rig whose pipeline reads its provider live.
    private static func started(_ limits: FlowLimits = FlowLimits()) async throws -> PipelineRig {
        let rig = PipelineRig(limits: limits, app, browser)
        await rig.pipeline.start()
        try await rig.eventually("The provider is read") { await rig.isLive() }
        return rig
    }

    // MARK: - From the providers to the store

    @Test func `a connection goes from its provider to the store, and one step is taken at a time`() async throws {
        let rig = try await Self.started()
        let flow = MadeFlow(1, Self.app)
        rig.provider.send(.appeared(flow.record()), .lookedAt(CoreBench.streamTime(0)))
        try await rig.pass(16, until: "It is stored") { await rig.rows().count == 1 }
        rig.provider.send(.ended(flow.record(lastSeen: 1, end: 6)), .lookedAt(CoreBench.streamTime(6)))
        try await rig.pass(16, until: "Its end is stored") { await rig.rows()[flow.id]?.isOpen == false }
        let model = await rig.sink.model
        #expect(Array(model.steps.prefix(4)) == ["scrub", "readLeftovers", "openRun", "write"])
        #expect(model.rows[flow.id]?.attribution.actor.key == ActorKey(of: Self.app.actor))
        #expect(model.refusals.isEmpty)
        #expect(await rig.sink.mostInside == 1)
        await rig.stop()
    }

    /// The process runs a browser's program between the seam's answer and the end of the reading: what was read belongs
    /// to neither, and is not written.
    @Test func `an answer that changes while the records are read is asked for again`() async throws {
        let rig = try await Self.started()
        let flow = MadeFlow(1, Self.app)
        let browser = MadeProcess.browser(Self.app.key.pid)
        rig.sessions.replaceOnceRead(by: browser)
        rig.provider.send(.appeared(flow.record()), .lookedAt(CoreBench.streamTime(0)))
        try await rig.pass(16, until: "It is stored") { await rig.rows().count == 1 }
        let row = await rig.rows()[flow.id]
        #expect(row?.attribution.actor.key == ActorKey(of: browser.actor))
        #expect(row?.facts.isFarEndNotKept == true)
        await rig.stop()
    }

    /// Two processes are due at once. The first turns out a browser's, and the answer about the second does not come:
    /// where the first went is cleared all the same, with no time passing.
    @Test func `what an answer takes back is written before the next process is asked about`() async throws {
        let rig = try await Self.started()
        let programs = [MadeProcess.renamed(20, signedAt: 40), .renamed(21, signedAt: 40)]
        programs.forEach { rig.sessions.add($0) }
        let flows = programs.enumerated().map { MadeFlow($0.offset + 1, $0.element) }
        rig.provider.send(.appeared(flows[0].record()), .lookedAt(CoreBench.streamTime(0)))
        try await rig.pass(1, until: "The first is handed over") {
            await rig.pipeline.core.open.count(of: .sampling) == 1
        }
        rig.provider.send(.appeared(flows[1].record()), .lookedAt(CoreBench.streamTime(rig.clock.seconds)))
        try await rig.pass(16, until: "Both are stored") { await rig.rows().count == 2 }
        #expect(await rig.rows().values.map(\.facts.isFarEndNotKept) == [false, false])

        rig.sessions.hold(programs[1].key)
        rig.clock.advance(by: .seconds(40))
        try await rig.eventually("The second is asked about") { rig.sessions.isAsked }
        try await rig.eventually("The first is cleared") {
            await rig.rows()[flows[0].id]?.facts.isFarEndNotKept == true
        }
        #expect(await rig.rows()[flows[1].id]?.facts.isFarEndNotKept == false)
        rig.sessions.release()
        try await rig.eventually("The second is cleared") {
            await rig.rows()[flows[1].id]?.facts.isFarEndNotKept == true
        }
        await rig.stop()
    }

    @Test func `a pipeline that is not started reads and writes nothing`() async {
        let rig = PipelineRig(Self.app)
        await rig.pipeline.change(to: BrowserList(bundlePaths: [], signatures: []), agents: .none) {}
        #expect(rig.provider.subscriptions == 0)
        #expect(await rig.sink.model.steps.isEmpty)
    }

    /// The provider's stream ends: it is read again a second later, and the time between is a gap.
    @Test func `a stream that ends is read again`() async throws {
        let rig = try await Self.started()
        let flows = (1 ... 2).map { MadeFlow($0, Self.app) }
        rig.provider.send(.appeared(flows[0].record()), .lookedAt(CoreBench.streamTime(0)))
        try await rig.pass(16, until: "The first is stored") { await rig.rows().count == 1 }
        rig.provider.setOpen([flows[1].record(lastSeen: rig.clock.seconds)])
        rig.provider.endStream()
        try await rig.eventually("The end of the stream is noted") { await !rig.isLive() }
        #expect(rig.provider.subscriptions == 1)
        try await rig.pass(2, until: "It is subscribed to again") { rig.provider.subscriptions == 2 }
        try await rig.pass(31, until: "The second is stored") { await rig.rows().count == 2 }
        let model = await rig.sink.model
        #expect(model.rows[flows[0].id]?.end?.end.time != nil)
        #expect(model.runs.count == 1)
        #expect(model.gaps.keys.map(\.reason) == [.notRunning])
        await rig.stop()
    }

    // MARK: - A store that is slow

    /// The store takes minutes over one step. The provider's events wait where they are once the queue is full, the
    /// asking goes on, and every connection is stored in the end.
    @Test func `a slow store stops the reading and loses nothing`() async throws {
        // The queue has room for thirty that are held, two places each, so none loses its place to a newer one.
        let rig = try await Self.started(FlowLimits(held: 40, queue: 60, batch: 25))
        await rig.sink.hold()
        let flows = (1 ... 300).map { MadeFlow($0, Self.app) }
        for flow in flows {
            rig.provider.send(.appeared(flow.record()))
        }
        try await rig.pass(120, until: "The queue is full and the reading waits") {
            let core = await rig.pipeline.core
            return !core.canRead(.sampling) && core.waiting.isEmpty
        }
        let core = await rig.pipeline.core
        #expect(core.queue.items.count <= 60)
        #expect(core.counts.pauses > 0)
        #expect(await rig.rows().isEmpty)
        await rig.sink.release()
        try await rig.pass(300, until: "All are stored") { await rig.rows().count == 300 }
        #expect(await rig.sink.model.refusals.isEmpty)
        #expect(await rig.sink.mostInside == 1)
        #expect(await rig.pipeline.counts.farEndsNotKept.lost == 0)
        await rig.stop()
    }

    @Test func `a step that fails is taken again by the timer`() async throws {
        let rig = PipelineRig(Self.app)
        let changes = Mutex<[Bool]>([])
        await rig.sink.fail([.notOpen, nil, .notOpen])
        await rig.pipeline.start { failing in changes.withLock { $0.append(failing) } }
        try await rig.pass(90, until: "The provider is read") { await rig.isLive() }
        #expect(await rig.sink.model.steps.prefix(5) == ["scrub", "scrub", "readLeftovers", "readLeftovers", "openRun"])
        #expect(await rig.pipeline.counts.writesFailed == 2)
        rig.provider.send(.appeared(MadeFlow(1, Self.app).record()), .lookedAt(CoreBench.streamTime(0)))
        try await rig.pass(90, until: "A batch went through") { await rig.pipeline.recoveries == 1 }
        #expect(changes.withLock(\.self) == [true, false])
        await rig.stop()
    }

    // MARK: - Browsers

    /// Where a browser went is told from memory for ten minutes after the connection ended, and never stored.
    @Test func `where a browser went is in memory only`() async throws {
        let rig = try await Self.started()
        let flow = MadeFlow(1, Self.browser)
        rig.provider.send(.appeared(flow.record()), .lookedAt(CoreBench.streamTime(0)))
        try await rig.pass(16, until: "It is stored") { await rig.rows().count == 1 }
        #expect(await rig.rows()[flow.id]?.facts.isFarEndNotKept == true)
        #expect(await rig.pipeline.recentFarEnd(of: flow.id)?.remote == FlowFact(flow.remote))
        let end = rig.clock.seconds
        rig.provider.send(.ended(flow.record(lastSeen: 0, end: end)))
        try await rig.pass(16, until: "Its end is stored") { await rig.rows()[flow.id]?.isOpen == false }
        #expect(await rig.pipeline.recentFarEnd(of: flow.id) != nil)
        rig.clock.advance(by: .seconds(601))
        #expect(await rig.pipeline.recentFarEnd(of: flow.id) == nil)
        await rig.stop()
    }

    /// What no signature settled is counted once the last write is done.
    @Test func `stopping counts what was stored on an answer that was not final`() async throws {
        let rig = try await Self.started()
        rig.sessions.add(.renamed(20, signedAt: nil))
        let flow = MadeFlow(1, .renamed(20))
        rig.provider.send(.appeared(flow.record()), .lookedAt(CoreBench.streamTime(0)))
        try await rig.pass(16, until: "It is stored") { await rig.rows().count == 1 }
        await rig.stop()
        #expect(await rig.rows()[flow.id]?.facts.isFarEndNotKept == false)
        #expect(await rig.pipeline.counts.farEndsUnsettled.quitting == 1)
    }

    @Test func `an app that joins the list is cleared at once`() async throws {
        let rig = try await Self.started()
        let flow = MadeFlow(1, Self.app)
        rig.provider.send(.appeared(flow.record()), .lookedAt(CoreBench.streamTime(0)))
        try await rig.pass(16, until: "It is stored") { await rig.rows().count == 1 }
        #expect(await rig.rows()[flow.id]?.facts.isFarEndNotKept == false)
        let longer = BrowserList(bundlePaths: [ObservedString("/Applications/Example.app")], signatures: [])
        await rig.pipeline.change(to: longer, agents: .none) {}
        try await rig.eventually("It is cleared, with no time passing") {
            await rig.rows()[flow.id]?.facts.isFarEndNotKept == true
        }
        await rig.stop()
    }
}

// MARK: - Erasing

extension FlowPipelineTests {
    /// The erase runs while no step is under way, everything held goes with it, and the provider is read again.
    @Test func `an erase waits for the store's step, and nothing from before comes back`() async throws {
        let rig = try await Self.started()
        let flows = (1 ... 2).map { MadeFlow($0, Self.app) }
        rig.provider.send(.appeared(flows[0].record()), .lookedAt(CoreBench.streamTime(0)))
        await rig.sink.hold()
        try await rig.pass(16, until: "A write is under way") { await rig.sink.inside == 1 }
        rig.provider.setOpen([flows[0].record(lastSeen: rig.clock.seconds)])
        let erasing = Task {
            try await rig.pipeline.erase(by: {
                #expect(await rig.sink.inside == 0)
                await rig.sink.erase()
            }, then: {
                #expect(await rig.pipeline.core.waiting.isEmpty)
                #expect(await !rig.isLive())
                return true
            })
        }
        // The reading has ended and the write is still under way: the erase must sit here until the store answers.
        try await rig.eventually("The erase has its turn") { await !rig.isLive() }
        #expect(await rig.sink.inside == 1)
        await rig.sink.release()
        try await result(of: erasing)?.get()
        try await rig.eventually("The provider is read again") {
            await rig.isLive() && rig.provider.subscriptions == 2
        }
        let later = rig.clock.seconds
        rig.provider.send(.appeared(MadeFlow(2, Self.app, at: later).record()), .lookedAt(CoreBench.streamTime(later)))
        try await rig.pass(31, until: "The new one is stored") { await !rig.rows().isEmpty }
        #expect(await rig.rows().keys.map(\.self) == [flows[1].id])
        await rig.stop()
    }

    /// The store could not be erased. What is held is still held, and the reading goes on under the same run.
    @Test func `an erase that fails forgets nothing`() async throws {
        let rig = try await Self.started()
        let flow = MadeFlow(1, Self.app)
        rig.provider.send(.appeared(flow.record()), .lookedAt(CoreBench.streamTime(0)))
        try await rig.eventually("It is held") { await rig.pipeline.core.waiting.count == 1 }
        rig.provider.setOpen([flow.record()])
        let erasing = Task { try await rig.pipeline.erase { throw EraseFailed() } }
        let erased = await result(of: erasing)
        #expect(throws: EraseFailed.self) { try erased?.get() }
        try await rig.pass(31, until: "It is stored") { await rig.rows().count == 1 }
        #expect(await rig.sink.model.runs.count == 1)
        #expect(await rig.rows()[flow.id]?.isOpen == true)
        await rig.stop()
    }

    // MARK: - Quitting

    @Test func `stopping writes what is held, forgets where browsers went and rebuilds what is owed`() async throws {
        let rig = try await Self.started()
        let flows = [MadeFlow(1, Self.app), MadeFlow(2, Self.browser)]
        rig.provider.send(
            .appeared(flows[0].record()), .appeared(flows[1].record()), .lookedAt(CoreBench.streamTime(0))
        )
        try await rig.eventually("They are held") { await rig.pipeline.core.waiting.count == 2 }
        #expect(await rig.stop(rebuilding: true) == .notOwed)
        // Nothing was asked yet, so neither is known not to be a browser's.
        #expect(await rig.rows().values.map(\.facts.isFarEndNotKept) == [true, true])
        #expect(await rig.pipeline.counts.farEndsNotKept.quitting == 2)
        #expect(await rig.pipeline.recentFarEnd(of: flows[1].id) == nil)
        #expect(await rig.sink.compactions == 1)

        let steps = await rig.sink.model.steps.count
        await rig.stop(rebuilding: true)
        await rig.pipeline.start()
        rig.clock.advance(by: .seconds(60))
        #expect(await rig.sink.compactions == 1)
        #expect(await rig.sink.model.steps.count == steps)
        #expect(rig.provider.subscriptions == 1)
    }

    /// The app gives up waiting for a quit, or the task that asked for it ends. What is held is written all the same.
    @Test func `stopping writes everything though its caller is cancelled`() async throws {
        let rig = try await Self.started()
        let flow = MadeFlow(1, Self.app)
        rig.provider.send(.appeared(flow.record()), .lookedAt(CoreBench.streamTime(0)))
        try await rig.eventually("It is held") { await rig.pipeline.core.waiting.count == 1 }
        await rig.sink.hold()
        let stopping = Task { await rig.pipeline.stop(rebuilding: true) }
        try await rig.eventually("The last write is under way") { await rig.sink.inside == 1 }
        stopping.cancel()
        await rig.sink.release()
        #expect(await result(of: stopping)?.get() == .notOwed)
        #expect(await rig.rows().count == 1)
        #expect(await rig.pipeline.counts.writesFailed == 0)
        #expect(await rig.sink.compactions == 1)
    }

    /// An erase and a stop asked for at once: each has its turn, and the pipeline ends stopped, with nothing stored.
    @Test func `an erase and a stop do not run into each other`() async throws {
        let rig = try await Self.started()
        let flow = MadeFlow(1, Self.app)
        rig.provider.send(.appeared(flow.record()), .lookedAt(CoreBench.streamTime(0)))
        try await rig.eventually("It is held") { await rig.pipeline.core.waiting.count == 1 }
        rig.provider.setOpen([flow.record()])
        let erasing = Task { try await rig.pipeline.erase { await rig.sink.erase() } }
        let stopping = Task { await rig.pipeline.stop(rebuilding: false) }
        try await result(of: erasing)?.get()
        #expect(await result(of: stopping) != nil)
        await rig.stop()
        rig.clock.advance(by: .seconds(60))
        #expect(await rig.sink.mostInside == 1)
        #expect(await rig.sink.inside == 0)
        #expect(await rig.rows().isEmpty)
    }
}
