// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightFlows
import SightNet
import Synchronization
import Testing

/// The browsers, the agents and what recognizes them change together (architecture §11.1). Every wait is bounded; the
/// limit is for a test that hangs.
@Suite(.timeLimit(.minutes(10)))
struct FlowPipelineChangeTests {
    /// Something a test holds up until it says go on.
    private final class Gate: Sendable {
        private let state = Mutex<(isOpen: Bool, waiting: [CheckedContinuation<Void, Never>])>((false, []))

        /// Whether someone waits.
        var isReached: Bool {
            state.withLock { !$0.waiting.isEmpty }
        }

        func wait() async {
            await withCheckedContinuation { continuation in
                let isOpen = state.withLock { state in
                    if !state.isOpen {
                        state.waiting.append(continuation)
                    }
                    return state.isOpen
                }
                if isOpen {
                    continuation.resume()
                }
            }
        }

        func open() {
            let waiting = state.withLock { state in
                defer { state = (true, []) }
                return state.waiting
            }
            waiting.forEach { $0.resume() }
        }
    }

    private static let app = MadeProcess.app(10)
    private static let agents = FlowAgents([(
        Fixture.agentKey, FlowAgent(kind: .bot, name: ObservedString("Renamed"))
    )])
    /// The example app is a browser, and nothing else is.
    private static let appOnly = BrowserList(bundlePaths: [ObservedString("/Applications/Example.app")], signatures: [])
    private static let nobody = BrowserList(bundlePaths: [], signatures: [])

    private static func started() async throws -> PipelineRig {
        let rig = PipelineRig(app, .helper(12))
        await rig.pipeline.start()
        try await rig.eventually("The provider is read") { await rig.isLive() }
        return rig
    }

    /// The example app joins the list and the helper leaves it. Until the recognizer has changed neither is stored with
    /// where it goes; after it the helper is.
    @Test func `while what recognizes the agents changes, the old list and the new one both count`() async throws {
        let rig = try await Self.started()
        let first = MadeFlow(1, Self.app)
        rig.provider.send(.appeared(first.record()), .lookedAt(CoreBench.streamTime(0)))
        try await rig.pass(16, until: "It is stored") { await rig.rows().count == 1 }
        #expect(await rig.rows()[first.id]?.facts.isFarEndNotKept == false)

        let gate = Gate()
        let changing = Task {
            await rig.pipeline.change(to: Self.appOnly, agents: Self.agents) { await gate.wait() }
        }
        try await rig.eventually("The recognizer is asked to change") { gate.isReached }
        #expect(await rig.pipeline.core.browsers == MadeProcess.browsers.union(Self.appOnly))
        #expect(await rig.pipeline.core.joiner.agents == Self.agents, "the names come first")
        try await rig.eventually("The app is cleared, with no time passing") {
            await rig.rows()[first.id]?.facts.isFarEndNotKept == true
        }
        let during = [MadeFlow(2, Self.app, at: 16), MadeFlow(3, .helper(12), at: 16)]
        for flow in during {
            rig.provider.send(.appeared(flow.record()))
        }
        rig.provider.send(.lookedAt(CoreBench.streamTime(rig.clock.seconds)))
        try await rig.pass(31, until: "Both are stored") { await rig.rows().count == 3 }
        for flow in during {
            #expect(await rig.rows()[flow.id]?.facts.isFarEndNotKept == true)
        }

        gate.open()
        await changing.value
        #expect(await rig.pipeline.core.browsers == Self.appOnly)
        let after = MadeFlow(4, .helper(12), at: rig.clock.seconds)
        rig.provider.send(.appeared(after.record()), .lookedAt(CoreBench.streamTime(rig.clock.seconds)))
        try await rig.pass(31, until: "It is stored") { await rig.rows().count == 4 }
        #expect(await rig.rows()[after.id]?.facts.isFarEndNotKept == false)
        #expect(await rig.rows()[during[1].id]?.facts.isFarEndNotKept == true, "nothing comes back")
        #expect(await rig.sink.model.refusals.isEmpty)
        await rig.pipeline.stop(rebuilding: false)
    }

    /// Two more are asked for while the first is under way, by callers of which one goes away.
    @Test func `changes are made one at a time, in the order asked for`() async throws {
        let rig = try await Self.started()
        let order = Mutex<[Int]>([])
        let gate = Gate()
        let first = Task {
            await rig.pipeline.change(to: Self.appOnly, agents: .none) {
                order.withLock { $0.append(1) }
                await gate.wait()
            }
        }
        try await rig.eventually("The first is under way") { gate.isReached }
        var latest = await rig.pipeline.latestChange
        let second = Task {
            await rig.pipeline.change(to: Self.nobody, agents: .none) { order.withLock { $0.append(2) } }
        }
        try await rig.eventually("The second is asked for") { await rig.pipeline.latestChange != latest }
        latest = await rig.pipeline.latestChange
        second.cancel()
        let third = Task {
            await rig.pipeline.change(to: MadeProcess.browsers, agents: Self.agents) { order.withLock { $0.append(3) } }
        }
        try await rig.eventually("The third is asked for") { await rig.pipeline.latestChange != latest }
        #expect(order.withLock(\.self) == [1])
        #expect(await rig.pipeline.core.browsers == MadeProcess.browsers.union(Self.appOnly))
        gate.open()
        for change in [first, second, third] {
            await change.value
        }
        #expect(order.withLock(\.self) == [1, 2, 3])
        #expect(await rig.pipeline.core.browsers == MadeProcess.browsers)
        #expect(await rig.pipeline.core.joiner.agents == Self.agents)
        await rig.pipeline.stop(rebuilding: false)
    }

    /// The recognizer must follow the lists though the pipeline is not running: others read what it recognizes.
    @Test func `a change before the start and one after the end are made too`() async throws {
        let rig = PipelineRig(Self.app)
        let count = Mutex(0)
        await rig.pipeline.change(to: Self.appOnly, agents: Self.agents) { count.withLock { $0 += 1 } }
        #expect(count.withLock(\.self) == 1)
        #expect(await rig.sink.model.steps.isEmpty)
        await rig.pipeline.start()
        try await rig.eventually("The store is told the new list") { await rig.sink.model.browsers == Self.appOnly }
        await rig.pipeline.stop(rebuilding: false)
        await rig.pipeline.change(to: Self.nobody, agents: .none) { count.withLock { $0 += 1 } }
        #expect(count.withLock(\.self) == 2)
        #expect(await rig.sink.model.browsers == Self.appOnly)
    }
}
