// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// How many holds wait, and what one becomes that ends without ever having been shown (policy-engine §6): where the
/// person asked to be asked, it is never passed over unasked.
@Suite("Hold queue: limits")
struct HoldQueueLimitTests {
    /// Reasons a flow is held, and whether the person asked to be asked about it.
    static let reasons: [(ReasonCode, isAskedFor: Bool)] = [
        (.rule, true), (.alwaysAsk, true), (.outerSession, true),
        (.scored, false), (.onNewFloor, false), (.inScopeNew, false), (.noScope, false), (.destinationNotKnown, false),
    ]

    /// A bench with 64 holds waiting, 16 from each of four agents.
    static func full() throws -> HoldBench {
        var bench = HoldBench()
        for agent in 0 ..< 4 {
            let session = Holder.session(Int32(agent), agent: AgentKey(rawValue: "agent-\(agent)"))
            for index in 0 ..< HoldQueue.mostForOneActor {
                _ = try bench.wait(bench.flow(session, to: Fixture.named("h\(index).example")))
            }
        }
        #expect(bench.queue.count == HoldQueue.mostWaiting)
        return bench
    }

    @Test func `the limits are 64 in all and 16 for one actor`() {
        #expect(HoldQueue.mostWaiting == 64)
        #expect(HoldQueue.mostForOneActor == 16)
    }

    @Test(arguments: reasons)
    func `the 65th hold does not wait, and passes only if nobody asked to be asked`(
        _ reason: (code: ReasonCode, isAskedFor: Bool)
    ) throws {
        var bench = try Self.full()
        let before = bench.queue
        let agent = bench.hold(bench.flow(reason: reason.code))
        #expect(agent.outcome == .endedAtOnce)
        #expect(agent.ends.map(\.ending) == [.noRoom(.stop)])
        let app = bench.hold(bench.flow(Holder.signedApp, reason: reason.code))
        #expect(app.ends.map(\.ending) == [.noRoom(reason.isAskedFor ? .stop : .pass)])
        #expect(app.ends.first?.wasShown == false)
        #expect(bench.queue == before)
        // A flow to a destination that is held already still joins.
        let joins = bench.flow(
            Holder.session(1, agent: AgentKey(rawValue: "agent-1")), to: Fixture.named("h7.example")
        )
        #expect(bench.hold(joins).request != nil)
    }

    /// Actors whose holds count towards one limit, each given by its number.
    static let crowds: [(String, @Sendable (Int, inout HoldBench) -> HeldFlow)] = [
        ("one session", { $1.flow(to: Fixture.named("h\($0).example")) }),
        ("the sessions of one agent", { $1.flow(Holder.session(Int32($0)), to: Fixture.named("h\($0).example")) }),
        ("one app, whatever it was taken for", {
            $1.flow(
                $0.isMultiple(of: 2) ? Holder.signedApp : .possibleAgent(signature: Holder.app),
                to: Fixture.named("h\($0).example")
            )
        }),
        ("the processes of unsigned programs", { $1.flow(.program, process: .known(Holder.process(Int32($0)))) }),
        ("unsigned programs with no known process", { $1.flow(.program, process: .unknown(.notReported)) }),
        ("macOS", { $1.flow(.system(strength: .observed), to: Fixture.named("h\($0).example")) }),
    ]

    @Test(arguments: crowds.indices)
    func `one actor cannot take up the queue`(_ index: Int) throws {
        let (what, make) = Self.crowds[index]
        var bench = HoldBench()
        for number in 0 ..< HoldQueue.mostForOneActor {
            _ = try bench.wait(make(number, &bench))
        }
        #expect(bench.queue.count == HoldQueue.mostForOneActor, "\(what)")
        for number in 16 ..< 80 {
            let admission = bench.hold(make(number, &bench))
            #expect(admission.outcome == .endedAtOnce, "\(what)")
            #expect(admission.ends.first?.wasShown == false, "\(what)")
        }
        // Another actor's flow still waits.
        let other = bench.flow(Holder.session(agent: Fixture.otherAgent), reason: .rule)
        #expect(bench.hold(other).request != nil, "\(what)")
    }

    @Test(arguments: reasons)
    func `past the limit for one actor its flow ends as any other nobody was shown`(
        _ reason: (code: ReasonCode, isAskedFor: Bool)
    ) throws {
        var bench = HoldBench()
        for index in 0 ..< HoldQueue.mostForOneActor {
            _ = try bench.wait(bench.flow(Holder.signedApp, to: Fixture.named("h\(index).example")))
        }
        let more = bench.hold(bench.flow(Holder.signedApp, reason: reason.code))
        #expect(more.ends.map(\.ending) == [.noRoom(reason.isAskedFor ? .stop : .pass)])
    }

    @Test(arguments: reasons)
    func `a hold whose time runs out behind others passes only if nobody asked to be asked`(
        _ reason: (code: ReasonCode, isAskedFor: Bool)
    ) throws {
        var bench = HoldBench()
        bench.hold(bench.flow(to: Fixture.named("a.example")))
        bench.hold(bench.flow(to: Fixture.named("b.example")))
        let app = try bench.wait(bench.flow(Holder.signedApp, reason: reason.code))
        bench.clock.advance(seconds: 60)
        let end = try #require(bench.look().last)
        #expect(end.hold == app)
        #expect(!end.wasShown)
        #expect(end.ending == .timedOut(reason.isAskedFor ? .stop : .pass))
    }

    /// Once shown for its whole countdown, the person was asked, and what nobody answers takes the default of
    /// policy-engine §6. Anything less is in `HoldAskedTests`.
    @Test(arguments: reasons)
    func `a hold that was shown takes its usual default`(_ reason: (code: ReasonCode, isAskedFor: Bool)) {
        var bench = HoldBench()
        bench.hold(bench.flow(Holder.signedApp, reason: reason.code))
        #expect(bench.queue.prompt?.onTimeout == .pass)
        bench.clock.advance(seconds: 30)
        #expect(bench.look().map(\.ending) == [.timedOut(.pass)])
    }

    @Test(arguments: reasons)
    func `with no app connected nobody was asked`(_ reason: (code: ReasonCode, isAskedFor: Bool)) throws {
        let expected = HoldEnding.noApp(reason.isAskedFor ? .stop : .pass)
        var alone = HoldBench(hasApp: false)
        #expect(alone.hold(alone.flow(Holder.signedApp, reason: reason.code)).ends.map(\.ending) == [expected])
        // One that was still queued when the app went away.
        var bench = HoldBench()
        bench.hold(bench.flow())
        let queued = try bench.wait(bench.flow(Holder.signedApp, reason: reason.code))
        let end = try #require(bench.queue.setApp(connected: false, at: bench.clock.now).last)
        #expect(end.hold == queued)
        #expect(end.ending == expected)
    }

    // MARK: The app's own queue

    @Test func `the app's queue holds no more than the filter's`() {
        var bench = HoldBench()
        var app = HoldQueue(settings: .standard, hasApp: true)
        for index in 0 ... HoldQueue.mostWaiting {
            let held = bench.flow(Holder.otherApp(index))
            let hold = HoldID(rawValue: Fixture.id(0x70000 + index))
            app.follow(HoldRequest(hold: hold, flow: held, terms: HoldTerms(settings: .standard, for: held)))
        }
        #expect(app.count == HoldQueue.mostWaiting)
    }

    @Test func `the app's queue takes in nothing of another person's`() {
        var bench = HoldBench()
        var app = HoldQueue(settings: .standard, hasApp: true)
        let held = bench.flow(isOtherAccount: true)
        app.follow(HoldRequest(
            hold: HoldID(rawValue: Fixture.id(1)), flow: held, terms: HoldTerms(settings: .standard, for: held)
        ))
        #expect(app == HoldQueue(settings: .standard, hasApp: true))
    }

    @Test func `the app's queue counts what still waits when it is told of flows that closed`() throws {
        var bench = HoldBench()
        var app = HoldQueue(settings: .standard, hasApp: true)
        let flows = (0 ..< 32).map { _ in bench.flow() }
        for held in flows {
            try app.follow(#require(bench.hold(held).request))
        }
        for held in flows.dropFirst(2) {
            _ = bench.queue.flowClosed(held.flow, at: bench.clock.now)
            app.follow(closed: held.flow)
        }
        #expect(app.prompt?.flowsWaiting == 2)
        #expect(app.prompt == bench.queue.prompt)
        // The 30 that joined and gave up have made room for retries in both.
        try app.follow(#require(bench.hold(bench.flow()).request))
        #expect(app.prompt?.flowsWaiting == 3)
        #expect(app.count == 1)
    }

    // MARK: Another person's program

    /// Whoever it is taken for and whatever held it: it is not held, asked about or recorded (`docs/decisions.md`
    /// #62 a).
    @Test(arguments: HoldStream.actors, [true, false])
    func `another person's flow goes through and nothing is left of it`(_ actor: FlowActor, hasApp: Bool) {
        for reason in Self.reasons.map(\.0) {
            var bench = HoldBench(hasApp: hasApp)
            let before = bench.queue
            let admission = bench.hold(bench.flow(actor, isOtherAccount: true, reason: reason))
            #expect(admission == HoldAdmission(outcome: .notHeld, ends: []))
            #expect(bench.queue == before)
        }
    }
}
