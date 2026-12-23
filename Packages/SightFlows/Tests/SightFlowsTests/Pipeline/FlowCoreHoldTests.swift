// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// A connection waits in memory until it is known whether it is a browser's, and for no longer than its bound
/// (store.md §15.8).
struct FlowCoreHoldTests {
    /// A bench with one process and one connection of it, reported at second 100 of the clock.
    private static func bench(_ process: MadeProcess) -> (bench: CoreBench, flow: MadeFlow) {
        var bench = CoreBench()
        bench.add(process)
        bench.pass(0)
        bench.subscribe()
        bench.subscribeToSessions()
        bench.pass(100)
        let flow = MadeFlow(1, process, at: 100)
        bench.look(.appeared(flow.record()))
        return (bench, flow)
    }

    // MARK: - Settled at once

    @Test func `a program ruled out by its signature is written with where it goes`() {
        var (bench, flow) = Self.bench(MadeProcess(pid: 10))
        #expect(bench.core.waiting.count == 1)
        bench.pass(0.4)
        #expect(bench.core.waiting.isEmpty)
        bench.commit()
        #expect(bench.isFarEndKept(flow) == true)
        #expect(bench.row(flow)?.attribution.joinFlags == [])
        #expect(bench.core.counts.farEndsKept.bySignature == 1)
    }

    /// The weaker evidence is counted apart.
    @Test func `a program ruled out only by its path is written, and counted apart`() {
        var (bench, flow) = Self.bench(MadeProcess(pid: 10, signedAt: nil))
        bench.pass(0.4)
        bench.commit()
        #expect(bench.isFarEndKept(flow) == true)
        #expect(bench.row(flow)?.attribution.joinFlags == .provisional)
        #expect(bench.core.counts.farEndsKept.byPath == 1)
        #expect(bench.core.counts.farEndsKept.bySignature == 0)
    }

    @Test func `an agent's connection is written, a browser it runs included`() {
        var browser = MadeProcess.browser(10)
        browser.session = Fixture.root
        browser.signedAt = nil
        var (bench, flow) = Self.bench(browser)
        bench.pass(0.4)
        bench.commit()
        #expect(bench.isFarEndKept(flow) == true)
        #expect(bench.core.counts.farEndsKept.inSession == 1)
        #expect(bench.core.tail.farEnd(of: flow.id) == nil)
    }

    @Test func `a browser is written at once without where it goes, which is held in memory`() throws {
        var (bench, flow) = Self.bench(.browser(10))
        bench.pass(0.4)
        bench.commit()
        let row = try #require(bench.row(flow))
        #expect(row.facts.isFarEndNotKept)
        #expect(row.facts.local == .unknown(.notKept))
        #expect(row.facts.hostName == .unknown(.notKept))
        #expect(bench.core.counts.farEndsNotKept.browser == 1)
        #expect(bench.core.counts.farEndsNotKept.lost == 0)
        #expect(bench.core.tail.farEnd(of: flow.id)?.remote == FlowFact(flow.remote))
    }

    // MARK: - Held

    /// The sampling provider's own pace: a new process is known at once, its signature one look later.
    @Test func `a program that could be a browser's helper is held until its signature says it is not`() {
        var process = MadeProcess(pid: 10, path: "/opt/copy/web-helper")
        process.signedAt = 105
        var (bench, flow) = Self.bench(process)
        bench.pass(4.9)
        #expect(bench.core.waiting.count == 1)
        bench.commit()
        #expect(bench.row(flow) == nil)
        // It is asked about every second from 0.4 s on.
        bench.pass(0.5)
        #expect(bench.core.waiting.isEmpty)
        bench.commit()
        #expect(bench.isFarEndKept(flow) == true)
        #expect(bench.row(flow)?.attribution.joinFlags == [])
    }

    @Test func `it is a browser's when the signature says so`() {
        var helper = MadeProcess.helper(10)
        helper.signedAt = 105
        var (bench, flow) = Self.bench(helper)
        bench.pass(5.4)
        bench.commit()
        #expect(bench.isFarEndKept(flow) == false)
        #expect(bench.core.counts.farEndsNotKept.browser == 1)
    }

    /// The bound, one moment before it and at it. Nothing of the connection is stored before, and its far end never is.
    @Test(arguments: [
        ("a program whose signature never comes", MadeProcess(pid: 10, path: "/opt/copy/web-helper", signedAt: nil)),
        ("a process the seam never answers for", MadeProcess(pid: 10, knownAt: nil)),
    ]) func `what is still open after fifteen seconds is written without where it goes`(
        name _: String,
        process: MadeProcess
    ) throws {
        var (bench, flow) = Self.bench(process)
        bench.pass(14.999)
        bench.commit()
        #expect(bench.row(flow) == nil)
        #expect(bench.core.waiting.count == 1)
        bench.pass(0.001)
        bench.commit()
        let row = try #require(bench.row(flow))
        #expect(row.facts.isFarEndNotKept)
        #expect(row.attribution.joinFlags == [.afterWait, .provisional])
        #expect(bench.core.counts.farEndsNotKept.timeLimit == 1)
        #expect(bench.core.counts.farEndsNotKept.browser == 0)
        #expect(bench.core.tail.farEnd(of: flow.id)?.remote == FlowFact(flow.remote))
    }

    /// Never the other way: a far end that was not kept is not stored later, whatever is learned.
    @Test func `an answer after the bound corrects who it was and not where it goes`() throws {
        var (bench, flow) = Self.bench(MadeProcess(pid: 10, knownAt: 130))
        bench.pass(15)
        bench.commit()
        #expect(bench.row(flow)?.attribution.actor.kind == .notKnown)
        bench.pass(25)
        bench.commit()
        let row = try #require(bench.row(flow))
        #expect(row.attribution.actor.key == ActorKey(of: MadeProcess(pid: 10).actor))
        #expect(row.attribution.joinFlags == .revised)
        #expect(row.facts.isFarEndNotKept)
        #expect(Self.revisions(bench).map(\.keepsFarEnd) == [false])
        #expect(bench.core.counts.revisions == 1)
        #expect(bench.core.counts.farEndsTakenBack == FlowCounts.FarEndsTakenBack())
    }

    @Test func `over the most that may be held, the oldest is written at once`() {
        var bench = CoreBench(limits: FlowLimits(held: 3))
        let process = MadeProcess(pid: 10, knownAt: nil)
        bench.add(process)
        bench.tick()
        bench.subscribe()
        let flows = (1 ... 4).map { MadeFlow($0, process) }
        for flow in flows.prefix(3) {
            bench.send(.appeared(flow.record()))
        }
        #expect(bench.core.waiting.count == 3)
        #expect(bench.core.counts.farEndsNotKept.roomLimit == 0)
        bench.send(.appeared(flows[3].record()))
        #expect(bench.core.waiting.count == 3)
        #expect(bench.core.waiting[flows[0].id] == nil)
        #expect(bench.core.counts.farEndsNotKept.roomLimit == 1)
        bench.commit()
        #expect(bench.isFarEndKept(flows[0]) == false)
        #expect(bench.row(flows[1]) == nil)
    }

    @Test func `a connection with no process is written at once, and never held`() {
        var bench = CoreBench()
        bench.tick()
        bench.subscribe()
        // A record without its process stays within no provider's table that reads processes exactly, unless it says
        // why: here a provider that could not.
        let flow = MadeFlow(1, nil)
        bench.look(.appeared(flow.record()))
        bench.commit()
        #expect(bench.isFarEndKept(flow) == false)
        #expect(bench.core.counts.farEndsNotKept.noProcess == 1)
        #expect(bench.row(flow)?.attribution.joinFlags == [])
    }

    // MARK: - What is said meanwhile

    /// The run is never said to be read past a connection the store does not have, so a crash covers it with a gap.
    @Test func `a run is not said to be read past a connection that is held`() {
        var (bench, _) = Self.bench(MadeProcess(pid: 10, knownAt: nil))
        // The look before the one that found it was the opening's, at second 0.
        bench.look()
        bench.pass(14)
        bench.look()
        bench.commit()
        #expect(bench.readThrough() == 0)
        bench.pass(1)
        bench.commit()
        #expect(bench.readThrough() == 114)
    }

    /// Its later records are taken into the one that is written, with the far end the first one gave.
    @Test func `what changes while it is held is in its first row`() throws {
        var process = MadeProcess(pid: 10)
        process.knownAt = 104.2
        var (bench, flow) = Self.bench(process)
        bench.pass(2)
        var later = flow.record(lastSeen: 102, sighted: false)
        later.remote = .known(Fixture.endpoint(.ipv4(198, 51, 100, 9), 443))
        bench.look(.updated(later))
        #expect(bench.core.counts.farEndsChanged == 1)
        bench.pass(2)
        bench.look(.ended(flow.record(lastSeen: 102, end: 104)))
        bench.pass(1)
        bench.commit()
        let row = try #require(bench.row(flow))
        #expect(row.facts.remote == FlowFact(flow.remote))
        #expect(row.facts.end?.time == Fixture.time(104))
        #expect(bench.sink.batches.flatMap(\.changes).count == 1)
        #expect(bench.core.open.count(of: .sampling) == 0)
    }

    /// Nothing of a held connection is in the queue, so no batch can carry it.
    @Test func `nothing that is held is in the write queue`() {
        let (bench, flow) = Self.bench(MadeProcess(pid: 10, knownAt: nil))
        #expect(bench.core.waiting[flow.id] != nil)
        #expect(!bench.core.queue.items.contains { $0.connection == flow.id })
    }

    // MARK: - Turning out a browser's late

    /// A program ruled out by its path whose signature then names a listed browser: one revision, and no far end left.
    @Test func `a program that turns out a browser's after it was written loses where it went`() {
        var helper = MadeProcess.helper(10)
        helper.path = "/opt/copy/renamed"
        helper.signedAt = 108
        var (bench, flow) = Self.bench(helper)
        bench.pass(0.4)
        bench.commit()
        #expect(bench.isFarEndKept(flow) == true)
        #expect(bench.core.counts.farEndsKept.byPath == 1)
        bench.pass(10)
        bench.commit()
        #expect(bench.isFarEndKept(flow) == false)
        #expect(bench.row(flow)?.attribution.joinFlags == .revised)
        #expect(bench.core.counts.revisions == 1)
        #expect(bench.core.counts.farEndsTakenBack.afterStored == 1)
        #expect(bench.core.counts.farEndsTakenBack.beforeStored == 0)
        #expect(Self.revisions(bench).map(\.keepsFarEnd) == [false])
        // Its later records carry none, and the memory has it from the next one on.
        bench.look(.ended(flow.record(lastSeen: 108, end: 110.4)))
        bench.commit()
        #expect(bench.isFarEndKept(flow) == false)
        #expect(bench.core.tail.farEnd(of: flow.id)?.ended == Fixture.time(110.4))
        #expect(bench.sink.refusals.isEmpty)
    }

    @Test func `a provisional answer is replaced once, and only by the final one`() {
        var (bench, flow) = Self.bench(MadeProcess(pid: 10, signedAt: 112))
        bench.pass(11)
        bench.commit()
        #expect(bench.row(flow)?.attribution.joinFlags == .provisional)
        bench.pass(30)
        bench.commit()
        #expect(bench.row(flow)?.attribution.joinFlags == .revised)
        #expect(bench.row(flow)?.attribution.process?.signing.isKnown == true)
        #expect(bench.isFarEndKept(flow) == true)
        #expect(bench.core.counts.revisions == 1)
    }

    /// The revisions the store was given, in order.
    private static func revisions(_ bench: CoreBench) -> [FlowRevision] {
        bench.sink.batches.flatMap(\.changes).compactMap { change in
            guard case let .revised(revision) = change else { return nil }
            return revision
        }
    }
}
