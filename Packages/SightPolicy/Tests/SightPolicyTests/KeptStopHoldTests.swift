// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// Which flows and which holds one answer of Keep stopped covers, where some of the flows have closed and several holds
/// are on the prompt (policy-engine §6).
@Suite("Kept stops: the holds one answer covers")
struct KeptStopHoldTests {
    typealias Targets = KeptStopTargetTests

    /// A host at an address of its own, where nothing else was held.
    static func apart(_ name: String) -> FlowDestination {
        Fixture.destination([Fixture.name(name)], address: Address.v4("198.51.100.9"))
    }

    /// The hold is about its first flow, whether or not the program has given up on it.
    @Test func `the name of a hold's first flow is covered though that flow has closed`() throws {
        var bench = HoldBench()
        let first = bench.flow(to: Targets.claiming("first.example"))
        let hold = try bench.wait(first)
        #expect(try bench.wait(bench.flow(to: Targets.claiming("second.example"))) == hold)
        #expect(bench.queue.flowClosed(first.flow, at: bench.clock.now).isEmpty)
        bench.answer(hold, .keepStopped)
        for name in ["first.example", "second.example"] {
            #expect(Targets.stop(&bench, Self.apart(name)) == hold, "\(name)")
        }
    }

    /// Nobody has answered for the address, and that is what the hold is about.
    @Test func `a hold whose first flow the answer does not cover waits on, though that flow has closed`() throws {
        var bench = HoldBench()
        let named = try bench.wait(bench.flow(to: Targets.kept))
        let bare = bench.flow(to: Targets.address)
        let hold = try bench.wait(bare)
        #expect(try bench.wait(bench.flow(to: Targets.claiming())) == hold)
        #expect(bench.queue.flowClosed(bare.flow, at: bench.clock.now).isEmpty)
        #expect(bench.answer(named, .keepStopped).ends.map(\.hold) == [named])
        #expect(bench.queue.prompt?.hold == hold)
    }

    /// A retry can still join it.
    @Test func `a hold elsewhere waits on, though every flow of it has closed`() throws {
        for answered in [Targets.kept, Targets.address] {
            var bench = HoldBench()
            let named = try bench.wait(bench.flow(to: answered))
            let other = bench.flow(to: Self.apart("other.example"))
            let hold = try bench.wait(other)
            #expect(bench.queue.flowClosed(other.flow, at: bench.clock.now).isEmpty)
            #expect(bench.answer(named, .keepStopped).ends.map(\.hold) == [named])
            #expect(try bench.wait(bench.flow(to: Self.apart("other.example"))) == hold)
        }
    }

    /// The prompt names one hold and stands for each at its destination, whatever held it.
    @Test func `the names on every hold of the prompt are covered, not only those of the one it names`() throws {
        var bench = HoldBench()
        let first = try bench.wait(bench.flow(to: Targets.claiming("first.example")))
        let second = try bench.wait(bench.flow(to: Targets.claiming("second.example"), reason: .rule))
        let host = try bench.wait(bench.flow(to: Self.apart("second.example")))
        #expect(Set([first, second, host]).count == 3 && bench.queue.prompt?.hold == first)
        #expect(bench.answer(first, .keepStopped).ends.map(\.hold) == [first, second, host])
        #expect(Targets.stop(&bench, Self.apart("first.example")) == first)
        #expect(Targets.stop(&bench, Self.apart("second.example")) == host)
    }

    /// A flow has two targets here, and what was said of the one is over.
    @Test func `an answer whose hour is over does not hide a later one that covers the flow too`() throws {
        let app = Holder.signedApp
        var (bench, _) = try KeptStopsTests.kept(app, to: Targets.address)
        bench.clock.advance(microseconds: KeptStopsTests.hour / 2)
        let later = try bench.wait(bench.flow(app, to: Self.apart("drop.example")))
        bench.answer(later, .keepStopped)
        bench.clock.advance(microseconds: KeptStopsTests.hour / 2)
        for retry in [Targets.claiming(), Targets.kept] {
            #expect(bench.keptStop(letThrough: bench.flow(app, to: retry))?.hold == later)
        }
        #expect(bench.keptStop(letThrough: bench.flow(app, to: Targets.address)) == nil)
    }
}
