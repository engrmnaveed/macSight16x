// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// What a flow whose address is not known is to the holds and to the review queue (policy-engine §2, §6, §9). The
/// evaluator itself decides each one here, so what a hold offers is held against what it does.
@Suite("Holds: an address that is not known")
struct HoldAddressNotKnownTests {
    typealias Case = DecisionCase

    /// A host by a name bound to the flow, at an address nobody gave.
    static let host = Fixture.destination([Fixture.name("drop.example")], address: nil)

    /// Decides a flow of the bench's session to that host, and gives it as it would be held.
    static func decide(_ policy: Policy, _ bench: inout HoldBench) throws -> (flow: HeldFlow, decision: Decision) {
        let session = try #require(Holder.session().asSession)
        let evaluator = Case.evaluator(policy, sessions: [session])
        let moment = EvaluationMoment(time: bench.clock.now.wall)
        let decision = evaluator.evaluate(bench.flow(to: host).key, facts: SignalCase.quiet, at: moment).decision
        return (bench.flow(to: host, reason: decision.reason), decision)
    }

    /// A scope that reaches anywhere, with a setting for something new.
    static func anywhere(_ onNew: OnNew) -> Policy {
        Case.policy(scopes: [Case.scope(mayReach: [.anywhere], onNew: onNew)])
    }

    @Test(arguments: [Case.policy(), anywhere(.hold), anywhere(.scored)])
    func `it is held, and each choice that lasts lets the next such flow through`(_ policy: Policy) throws {
        for (choice, reason) in [(HoldChoice.addToScope, ReasonCode.inScope), (.allowForSession, .grant)] {
            var bench = HoldBench()
            let (flow, decision) = try Self.decide(policy, &bench)
            #expect(decision.answer == Case.Answer(verdict: .hold, reason: .destinationNotKnown))
            _ = try bench.wait(flow)
            #expect(bench.queue.prompt?.choices == HoldChoice.allCases)
            let change = try #require(bench.change(choice))
            let next = try Self.decide(policy.applying(change), &bench).decision
            #expect(next.answer == Case.Answer(verdict: .pass, reason: reason), "\(choice)")
        }
    }

    @Test func `it shares a hold with the host's other flows, and what was kept stopped there stops it`() throws {
        var bench = HoldBench()
        let hold = try bench.wait(bench.flow())
        let held = try Self.decide(Case.policy(), &bench).flow
        #expect(try bench.wait(held) == hold)
        bench.answer(hold, .keepStopped)
        // In a scope that reaches anywhere the setting for something new lets it through with a note, which is not the
        // person's word on this host.
        let noted = try Self.decide(Self.anywhere(.note), &bench)
        #expect(noted.decision.answer == Case.Answer(verdict: .note, reason: .destinationNotKnown))
        #expect(bench.queue.keptStop(letThrough: noted.flow, by: noted.decision)?.hold == hold)
    }

    @Test(arguments: [(OnNew.note, ReviewItem.Cause.noted), (.stop, .stopped)])
    func `what the setting for something new noted or stopped goes to the queue`(
        _ onNew: OnNew,
        cause: ReviewItem.Cause
    ) throws {
        var bench = HoldBench()
        let (flow, decision) = try Self.decide(Self.anywhere(onNew), &bench)
        #expect(decision.reason == .destinationNotKnown)
        let id = ReviewItemID(rawValue: Fixture.id(2))
        let item = try #require(ReviewItem(id: id, flow, decided: decision.verdict))
        #expect(item.cause == cause)
        #expect(item.place == .queue)
    }
}
