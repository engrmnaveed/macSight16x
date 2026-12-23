// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// The deadline, the queue, the cap and the defaults of policy-engine §6, on a manual clock.
@Suite("Hold queue: time")
struct HoldQueueTimeTests {
    @Test func `a shown hold ends 30 seconds after it was shown and not a microsecond before`() throws {
        var bench = HoldBench()
        let hold = try bench.wait(bench.flow())
        #expect(bench.queue.nextDeadline == ManualClock.start + 30_000_000)
        bench.clock.advance(microseconds: 29_999_999)
        #expect(bench.look().isEmpty)
        #expect(bench.queue.prompt?.hold == hold)
        bench.clock.advance(microseconds: 1)
        let ends = bench.look()
        #expect(ends.map(\.hold) == [hold])
        #expect(ends.first?.ending == .timedOut(.stop))
        #expect(ends.first?.wasShown == true)
        #expect(bench.queue.prompt == nil)
        #expect(bench.queue.nextDeadline == nil)
    }

    @Test func `the countdown of a queued hold starts when it is shown`() throws {
        var bench = HoldBench()
        let first = try bench.wait(bench.flow())
        bench.clock.advance(seconds: 5)
        let second = try bench.wait(bench.flow(to: Fixture.named("other.example")))
        #expect(bench.queue.prompt?.hold == first)
        bench.clock.advance(seconds: 10)
        bench.answer(first, .keepStopped)
        #expect(bench.queue.prompt?.hold == second)
        #expect(bench.queue.prompt?.deadline == ManualClock.start + 45_000_000)
    }

    @Test func `no hold waits more than 60 seconds from its pause, shown or queued`() throws {
        var bench = HoldBench()
        var holds: [HoldID] = []
        for name in ["a.example", "b.example", "c.example", "d.example"] {
            try holds.append(bench.wait(bench.flow(to: Fixture.named(name))))
        }
        bench.clock.advance(seconds: 60)
        let ends = bench.look()
        #expect(ends.map(\.hold) == holds)
        #expect(ends.map { $0.ended.steady - ManualClock.start } == [30_000_000, 60_000_000, 60_000_000, 60_000_000])
        #expect(ends.map(\.wasShown) == [true, true, false, false])
        #expect(bench.queue.prompt == nil)
    }

    @Test func `a hold shown late has only what is left of its 60 seconds`() throws {
        var bench = HoldBench()
        let first = try bench.wait(bench.flow(to: Fixture.named("a.example")))
        let second = try bench.wait(bench.flow(to: Fixture.named("b.example")))
        let third = try bench.wait(bench.flow(to: Fixture.named("c.example")))
        bench.clock.advance(seconds: 20)
        bench.allowOnce(all: first)
        bench.clock.advance(seconds: 25)
        bench.allowOnce(all: second)
        #expect(bench.queue.prompt?.hold == third)
        #expect(bench.queue.prompt?.deadline == ManualClock.start + 60_000_000)
        bench.clock.advance(microseconds: 14_999_999)
        #expect(bench.look().isEmpty)
        bench.clock.advance(microseconds: 1)
        #expect(bench.look().map(\.hold) == [third])
    }

    @Test func `a hold still queued at its cap ends there, unshown`() throws {
        let settings = try PolicySettings(
            noteFrom: 3, holdFrom: 6, holdTimeoutSeconds: 40, holdCapSeconds: 60, agentTimeout: .stop, appTimeout: .pass
        )
        var bench = HoldBench(settings: settings)
        let first = try bench.wait(bench.flow(to: Fixture.named("a.example")))
        bench.clock.advance(seconds: 35)
        let second = try bench.wait(bench.flow(to: Fixture.named("b.example")))
        bench.queue.settings = try PolicySettings(
            noteFrom: 3, holdFrom: 6, holdTimeoutSeconds: 5, holdCapSeconds: 5, agentTimeout: .stop, appTimeout: .pass
        )
        let third = try bench.wait(bench.flow(to: Fixture.named("c.example")))
        bench.clock.advance(seconds: 5)
        let ends = bench.look()
        #expect(ends.map(\.hold) == [first, third])
        #expect(ends.map(\.wasShown) == [true, false])
        #expect(bench.queue.prompt?.hold == second)
    }

    @Test func `one look or thousands come to the same ends`() {
        for seed in FuzzRun(defaultCount: 40).seeds {
            var random = TableRandom(seed: seed)
            var often = HoldBench()
            var rarely = HoldBench()
            var oftenEnds: [HoldEnd] = []
            var rarelyEnds: [HoldEnd] = []
            for _ in 0 ..< 12 {
                let name = "h\(random.below(6)).example"
                oftenEnds += often.hold(often.flow(to: Fixture.named(name))).ends
                rarelyEnds += rarely.hold(rarely.flow(to: Fixture.named(name))).ends
                let gap = Int64(random.below(20_000_000))
                for _ in 0 ..< 50 {
                    often.clock.advance(microseconds: gap / 50)
                    oftenEnds += often.look()
                }
                rarely.clock.advance(microseconds: gap / 50 * 50)
            }
            often.clock.advance(seconds: 61)
            rarely.clock.advance(seconds: 61)
            oftenEnds += often.look()
            rarelyEnds += rarely.look()
            #expect(oftenEnds == rarelyEnds, "seed \(seed)")
            #expect(oftenEnds.allSatisfy { $0.ended.steady - $0.record.paused.steady <= 60_000_000 })
        }
    }

    @Test(arguments: [-86400, -1, 1, 86400])
    func `setting the Mac's clock moves no deadline`(_ seconds: Int64) throws {
        var bench = HoldBench()
        let hold = try bench.wait(bench.flow())
        let paused = bench.clock.now
        bench.clock.setWall(bySeconds: seconds)
        bench.clock.advance(microseconds: 29_999_999)
        #expect(bench.look().isEmpty)
        bench.clock.advance(microseconds: 1)
        let ends = bench.look()
        #expect(ends.map(\.hold) == [hold])
        // Dated from the pause, so the filter and the app give one date whatever their wall clocks say.
        #expect(ends.first?.ended == paused.moved(toSteady: paused.steady + 30_000_000))
    }

    @Test func `the clocks' ends do not overflow`() {
        let last = HoldMoment(steady: .max, wall: PolicyTime(microseconds: .max))
        #expect(HoldMoment.steady(.max, plusSeconds: 60) == .max)
        #expect(last.moved(toSteady: .min).steady == .min)
        #expect(HoldMoment(steady: .min, wall: last.wall).moved(toSteady: .max).wall == last.wall)
    }

    static let everyone: [(FlowActor, isAgent: Bool)] = [
        (Holder.session(), true),
        (Holder.session(kind: .bot), true),
        (.app(signature: Holder.app), false),
        (.app(signature: nil), false),
        (.possibleAgent(signature: Holder.app), false),
        (.system(strength: .observed), false),
        (.program, false),
        (.notKnown, false),
    ]

    @Test(arguments: everyone, PolicySettings.TimeoutVerdict.allCases)
    func `a timeout takes the setting for agents and bots, or the one for apps`(
        _ holder: (actor: FlowActor, isAgent: Bool),
        agents: PolicySettings.TimeoutVerdict
    ) throws {
        let apps: PolicySettings.TimeoutVerdict = agents == .stop ? .pass : .stop
        let settings = try PolicySettings(
            noteFrom: 3, holdFrom: 6, holdTimeoutSeconds: 30, holdCapSeconds: 60, agentTimeout: agents, appTimeout: apps
        )
        let expected = holder.isAgent ? agents : apps
        var bench = HoldBench(settings: settings)
        bench.hold(bench.flow(holder.actor))
        bench.clock.advance(seconds: 30)
        #expect(bench.look().map(\.ending) == [.timedOut(expected)])

        var alone = HoldBench(settings: settings, sight: .noApp)
        let admission = alone.hold(alone.flow(holder.actor))
        #expect(admission.outcome == .endedAtOnce)
        #expect(admission.ends.map(\.ending) == [.noApp(expected)])
        #expect(admission.ends.first?.ended == alone.clock.now)
        #expect(admission.ends.first?.wasShown == false)
        #expect(admission.ends.first?.flows.count == 1)
    }

    @Test func `the standard settings stop agents and bots and pass apps`() {
        #expect(PolicySettings.standard.agentTimeout == .stop)
        #expect(PolicySettings.standard.appTimeout == .pass)
        #expect(PolicySettings.standard.holdTimeoutSeconds == 30)
        #expect(PolicySettings.standard.holdCapSeconds == 60)
    }

    @Test func `a setting changed while a hold waits is for later holds`() throws {
        var bench = HoldBench()
        let hold = try bench.wait(bench.flow())
        bench.queue.settings = try PolicySettings(
            noteFrom: 3, holdFrom: 6, holdTimeoutSeconds: 5, holdCapSeconds: 5, agentTimeout: .pass, appTimeout: .pass
        )
        bench.clock.advance(seconds: 29)
        #expect(bench.look().isEmpty)
        bench.clock.advance(seconds: 1)
        #expect(bench.look().map(\.ending) == [.timedOut(.stop)])
        #expect(bench.allowOnce(all: hold).result == .notWaiting)
        bench.hold(bench.flow(to: Fixture.named("later.example")))
        bench.clock.advance(seconds: 5)
        #expect(bench.look().map(\.ending) == [.timedOut(.pass)])
    }

    @Test func `losing the app ends everything that waits, each by its own default`() throws {
        var bench = HoldBench()
        let agent = try bench.wait(bench.flow())
        let app = try bench.wait(bench.flow(.app(signature: Holder.app)))
        bench.clock.advance(seconds: 3)
        let ends = bench.setSight(.noApp)
        #expect(ends.map(\.hold) == [agent, app])
        #expect(ends.map(\.ending) == [.noApp(.stop), .noApp(.pass)])
        #expect(ends.allSatisfy { $0.ended == bench.clock.now })
        #expect(bench.queue.prompt == nil)
        #expect(bench.setSight(.inSight).isEmpty)
        #expect(bench.hold(bench.flow()).request != nil)
    }

    // MARK: What was due ends first, whatever the call is for

    @Test func `a flow that closes after its hold was due got the hold's verdict`() throws {
        var bench = HoldBench()
        let held = bench.flow()
        let hold = try bench.wait(held)
        bench.clock.advance(seconds: 31)
        let ends = bench.queue.flowClosed(held.flow, at: bench.clock.now)
        #expect(ends.map(\.hold) == [hold])
        #expect(ends.first?.flows == [held.flow])
    }

    @Test func `a pause after a hold was due does not claim it`() {
        var bench = HoldBench()
        bench.hold(bench.flow())
        bench.clock.advance(seconds: 31)
        #expect(bench.queue.pause(nil, at: bench.clock.now).map(\.ending) == [.timedOut(.stop)])
    }

    /// Two flows paused at almost the same moment can be taken in the other way round.
    @Test func `a flow taken in late is asked about in its turn, and does not take the prompt`() throws {
        var bench = HoldBench()
        let early = bench.flow(to: Fixture.named("early.example"))
        bench.clock.advance(microseconds: 1)
        let shown = try bench.wait(bench.flow(to: Fixture.named("shown.example")))
        bench.clock.advance(microseconds: 1)
        let queued = try bench.wait(bench.flow(to: Fixture.named("queued.example")))
        let late = try bench.wait(early)
        var order: [HoldID] = []
        while let hold = bench.queue.prompt?.hold {
            order.append(hold)
            bench.answer(hold, .keepStopped)
        }
        #expect(order == [shown, late, queued])
    }

    /// Calls can come with moments out of order: an answer read before a flow was paused, and taken after.
    @Test func `a countdown never starts before the hold's own pause`() throws {
        var bench = HoldBench()
        let early = bench.clock.now
        let first = try bench.wait(bench.flow(to: Fixture.named("a.example")))
        bench.clock.advance(seconds: 10)
        bench.hold(bench.flow(to: Fixture.named("b.example")))
        let answer = HoldResolution(hold: first, alsoDrawn: [], answer: bench.allowOnce(first))
        _ = bench.queue.resolve(answer, at: early, newHold: HoldID(rawValue: Fixture.id(1)))
        #expect(bench.queue.prompt?.deadline == bench.clock.now.steady + 30_000_000)
    }
}
