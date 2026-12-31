// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// What the app or the person changes while the pipeline runs: the browsers, the agents, an erase, and quitting.
struct FlowCoreChangesTests {
    private static let app = MadeProcess.app(10)
    private static let bundle = "/Applications/Example.app"

    private static func bench(_ browsers: BrowserList = MadeProcess.browsers) -> CoreBench {
        var bench = CoreBench(browsers: browsers)
        bench.add(app, .browser(11), .helper(12))
        bench.tick()
        bench.subscribe()
        bench.subscribeToSessions()
        return bench
    }

    private static func list(_ bundles: String..., signatures: [BrowserSignature] = []) -> BrowserList {
        BrowserList(bundlePaths: bundles.map { ObservedString($0) }, signatures: signatures)
    }

    // MARK: - The browsers

    /// An app joins the list: what is stored is cleared before anything else is written, what waits in the queue is
    /// put right first, and what comes later follows the new list.
    @Test func `an app that joins the list loses where it went, everywhere`() {
        var bench = Self.bench()
        let flows = (1 ... 4).map { MadeFlow($0, Self.app) }
        bench.look(.appeared(flows[0].record()))
        bench.pass(15)
        #expect(bench.isFarEndKept(flows[0]) == true)
        // One is written and has news waiting, one waits whole, one is held.
        bench.look(.updated(flows[0].record(lastSeen: 15, sighted: false)), .appeared(flows[1].record(lastSeen: 15)))
        bench.pass(1)
        bench.send(.appeared(flows[2].record(lastSeen: 16)))
        #expect(bench.core.waiting.count == 1)
        bench.core.use(Self.list(Self.bundle))
        bench.commit()
        #expect(bench.sink.steps.suffix(2) == ["scrub", "write"])
        #expect(bench.sink.browsers == Self.list(Self.bundle))
        bench.pass(1)
        bench.look(.updated(flows[0].record(lastSeen: 17)), .appeared(flows[3].record(lastSeen: 17)))
        bench.pass(1)
        bench.commit()
        #expect(flows.map { bench.isFarEndKept($0) } == [false, false, false, false])
        #expect(bench.sink.refusals.isEmpty)
        #expect(bench.core.tail.farEnd(of: flows[0].id) != nil, "its news is held in memory from then on")
    }

    @Test func `an app that leaves the list is stored with where it goes from its next connection on`() {
        var bench = Self.bench(Self.list(Self.bundle))
        let flows = (1 ... 2).map { MadeFlow($0, Self.app) }
        bench.look(.appeared(flows[0].record()))
        bench.pass(1)
        bench.commit()
        bench.core.use(Self.list())
        bench.look(.updated(flows[0].record(sighted: false)), .appeared(flows[1].record()))
        bench.pass(1)
        bench.commit()
        #expect(flows.map { bench.isFarEndKept($0) } == [false, true])
        #expect(bench.sink.refusals.isEmpty)
    }

    /// A program known only by its signature is stored under its own actor. What waits is put right here, and what is
    /// stored in the store, which leaves the far end out of what still comes of it.
    @Test func `a program that joins by its signature is cleared where it is stored and where it waits`() {
        var bench = Self.bench(Self.list())
        let helper = MadeProcess.helper(12)
        let flows = (1 ... 2).map { MadeFlow($0, helper) }
        bench.look(.appeared(flows[0].record()))
        bench.pass(1)
        bench.commit()
        #expect(bench.isFarEndKept(flows[0]) == true)
        bench.look(.updated(flows[0].record(sighted: false)), .appeared(flows[1].record()))
        bench.pass(1)
        bench.core.use(MadeProcess.browsers)
        bench.commit()
        #expect(flows.map { bench.isFarEndKept($0) } == [false, false])
        #expect(bench.row(flows[0])?.facts.sighted == false)
        #expect(bench.sink.refusals.isEmpty)
    }

    /// A revision that waits and would keep a far end is put right too, with the news after it.
    @Test func `a revision that waits is put right`() {
        var bench = Self.bench(Self.list())
        var process = MadeProcess.app(13)
        process.signedAt = 4
        bench.add(process)
        let flow = MadeFlow(1, process)
        bench.look(.appeared(flow.record()))
        bench.pass(1)
        bench.commit()
        #expect(bench.row(flow)?.attribution.joinFlags == .provisional)
        bench.pass(5)
        #expect(bench.core.queue.items.count == 1)
        bench.look(.updated(flow.record(lastSeen: 6, sighted: false)))
        bench.core.use(Self.list(Self.bundle))
        bench.commit()
        #expect(bench.isFarEndKept(flow) == false)
        #expect(bench.row(flow)?.attribution.joinFlags == .revised)
        #expect(bench.sink.refusals.isEmpty)
    }

    /// The clearing fails and the list is changed back before it is tried again: the store still has where the
    /// connection goes, so its later records must go on saying it.
    @Test func `a list changed back after a clearing that failed changes nothing`() {
        var bench = Self.bench(Self.list())
        let flow = MadeFlow(1, Self.app)
        bench.look(.appeared(flow.record()))
        bench.pass(1)
        bench.commit()
        bench.sink.failures = [.writeFailed]
        bench.core.use(Self.list(Self.bundle))
        bench.takeSteps()
        #expect(bench.sink.steps.last == "scrub")
        bench.core.use(Self.list())
        bench.look(.updated(flow.record(sighted: false)))
        bench.pass(16)
        bench.commit()
        #expect(bench.isFarEndKept(flow) == true)
        #expect(bench.row(flow)?.facts.sighted == false)
        #expect(bench.sink.refusals.isEmpty)
    }

    /// The list is changed back while the store clears by it: what it cleared stays cleared.
    @Test func `a list changed back during a clearing leaves cleared what was`() {
        var bench = Self.bench(Self.list())
        let flows = (1 ... 2).map { MadeFlow($0, Self.app) }
        bench.look(.appeared(flows[0].record()))
        bench.pass(1)
        bench.commit()
        bench.storeAnswers = false
        bench.core.use(Self.list(Self.bundle))
        bench.takeSteps()
        bench.core.use(Self.list())
        bench.look(.updated(flows[0].record(sighted: false)))
        bench.answerStore()
        bench.look(.appeared(flows[1].record(lastSeen: 1)))
        bench.pass(1)
        bench.commit()
        #expect(flows.map { bench.isFarEndKept($0) } == [false, true])
        #expect(bench.row(flows[0])?.facts.sighted == false)
        #expect(bench.sink.refusals.isEmpty)
    }

    /// No write is taken before the store was told the browsers. Were it ever asked too early, it says so, and the
    /// pipeline tells it and hands the same batch over again.
    @Test func `a store that does not know the browsers is told them, and nothing is lost`() {
        var bench = Self.bench()
        let flow = MadeFlow(1, Self.app)
        bench.look(.appeared(flow.record()))
        bench.pass(1)
        bench.sink.failures = [.browsersNotNamed]
        bench.commit()
        #expect(bench.row(flow) == nil)
        bench.pass(16)
        #expect(bench.sink.steps.suffix(3) == ["write", "scrub", "write"])
        #expect(bench.isFarEndKept(flow) == true)
        #expect(bench.core.counts.changesRefused == 0)
    }

    @Test func `the same list again asks nothing of the store`() {
        var bench = Self.bench()
        let steps = bench.sink.steps
        bench.core.use(MadeProcess.browsers)
        bench.takeSteps()
        #expect(bench.sink.steps == steps)
    }

    // MARK: - The agents

    @Test func `connections are named by the registry in use when they are handed over`() {
        var bench = Self.bench()
        let tool = MadeProcess.tool(14)
        bench.add(tool)
        let flows = (1 ... 2).map { MadeFlow($0, tool) }
        bench.look(.appeared(flows[0].record()))
        bench.pass(1)
        bench.core.use(FlowAgents([(Fixture.agentKey, FlowAgent(kind: .bot, name: ObservedString("Renamed")))]))
        bench.look(.appeared(flows[1].record()))
        bench.pass(1)
        bench.commit()
        #expect(bench.row(flows[0])?.attribution.actor.kind == .agent)
        #expect(bench.row(flows[1])?.attribution.actor.kind == .bot)
        #expect(bench.row(flows[1])?.attribution.actor.fallbackName?.text == ObservedString("Renamed"))
    }

    // MARK: - Erasing

    /// Everything goes: the queue, what is held, the recent far ends. A connection first seen before the erase is
    /// never written again, whatever its provider says of it later, and a new one is.
    @Test func `nothing from before an erase comes back`() throws {
        var bench = Self.bench()
        let before = (1 ... 3).map { MadeFlow($0, Self.app) } + [MadeFlow(4, .browser(11))]
        bench.look(.appeared(before[0].record()), .appeared(before[3].record()))
        bench.pass(15)
        bench.look(.appeared(before[1].record(lastSeen: 15)))
        bench.pass(1)
        bench.send(.appeared(before[2].record(lastSeen: 16)))
        #expect(bench.core.queue.items.count == 1)
        #expect(bench.core.waiting.count == 1)
        #expect(bench.core.tail.openCount == 1)

        bench.core.streamEnded(.sampling)
        bench.sink.erase()
        bench.core.erase(at: bench.moment)
        #expect(bench.core.tail.openCount == 0)
        let after = MadeFlow(5, Self.app, at: 17)
        bench.pass(1)
        bench.subscribe(.sampling, before.map { $0.record(lastSeen: 17) } + [after.record()])
        bench.subscribeToSessions()
        bench.look(.updated(before[0].record(lastSeen: 17, sighted: false)))
        bench.pass(3)
        bench.look(.ended(before[1].record(lastSeen: 17, end: 20)))
        bench.pass(1)
        bench.commit()
        #expect(bench.sink.rows.keys.map(\.self) == [after.id])
        #expect(bench.sink.runs.count == 1)
        #expect(bench.core.counts.recordsRefused == 0)
        #expect(bench.core.lanes[.sampling]?.erased.count == 3)
        #expect(bench.core.tail.farEnd(of: before[3].id) == nil)
        // The store is told the browsers again, and not asked what was left: the erase left nothing.
        let last = try #require(bench.sink.steps.lastIndex(of: "scrub"))
        #expect(bench.sink.steps[last...].prefix(3) == ["scrub", "openRun", "write"])
    }
}

extension FlowCoreChangesTests {
    @Test func `a subscription replay at the instant of deletion brings no connection back`() {
        var bench = Self.bench()
        let old = MadeFlow(1, Self.app)
        bench.look(.appeared(old.record()))
        bench.core.streamEnded(.sampling)
        bench.sink.erase()
        bench.core.erase(at: bench.moment)
        bench.subscribe(.sampling, [old.record()])
        bench.subscribeToSessions()
        bench.pass(3)
        bench.commit()
        #expect(bench.sink.rows.isEmpty)
    }

    /// An answer that was on its way when the person erased tells of a process from before.
    @Test func `an answer that comes after the erase writes nothing`() {
        var bench = Self.bench()
        var process = Self.app
        process.exitAt = 0.1
        bench.add(process)
        bench.look(.appeared(MadeFlow(1, process).record()))
        bench.pass(0.3)
        let asked = FlowMoment(elapsed: .seconds(0.4), store: Fixture.time(0.4))
        #expect(bench.core.takeAsk(at: asked) == process.key)
        bench.core.erase(at: asked)
        bench.core.take(process.answer(at: 0.4), of: process.key, at: asked)
        #expect(bench.core.queue.items.isEmpty)
        #expect(bench.core.asks.isEmpty)
    }

    // MARK: - Quitting

    /// What is held is written with what is known of it, its far end not kept, and counted by why. The runs get no end.
    @Test func `quitting writes everything that waits, and keeps no far end whose question is open`() {
        var bench = Self.bench()
        let slow = MadeProcess(pid: 20, knownAt: nil)
        bench.add(slow)
        let flows = [MadeFlow(1, Self.app), MadeFlow(2, slow), MadeFlow(3, .browser(11))]
        bench.look(.appeared(flows[0].record()), .appeared(flows[2].record()))
        bench.pass(1)
        bench.look(.appeared(flows[1].record(lastSeen: 1)))
        bench.quit()
        #expect(flows.map { bench.isFarEndKept($0) } == [true, false, false])
        #expect(bench.core.counts.farEndsNotKept.quitting == 1)
        #expect(bench.core.counts.farEndsNotKept.browser == 1)
        #expect(bench.core.tail.openCount == 0)
        #expect(bench.core.queue.items.isEmpty)
        #expect(bench.readThrough() == 1)
        #expect(bench.sink.progress.values.allSatisfy { $0.ended == nil })
        #expect(bench.core.nextStep(at: bench.moment) == nil)
    }

    /// An opening that was not applied to its end is written whole as well.
    @Test func `quitting writes what an opening still had to apply`() {
        var bench = CoreBench(limits: FlowLimits(held: 5, queue: 20, batch: 4))
        let slow = MadeProcess(pid: 20, knownAt: nil)
        bench.add(slow)
        bench.tick()
        bench.subscribe(.sampling, (1 ... 100).map { MadeFlow($0, slow).record() })
        #expect(bench.core.effects.count > 5)
        bench.quit()
        #expect(bench.sink.rows.count == 100)
        #expect(bench.core.counts.farEndsNotKept.quitting == 100)
        #expect(bench.readThrough() == 0)
    }

    @Test func `quitting with a store that fails tries once and stops`() {
        var bench = Self.bench()
        bench.look(.appeared(MadeFlow(1, Self.app).record()))
        bench.sink.failures = [.writeFailed, .writeFailed]
        bench.quit()
        #expect(bench.sink.failures.count == 1)
        #expect(bench.sink.rows.isEmpty)
    }
}
