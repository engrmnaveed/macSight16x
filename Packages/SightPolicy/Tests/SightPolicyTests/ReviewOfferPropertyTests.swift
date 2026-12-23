// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// On random policies, an action does what it is offered for: the policy that results is compiled, and the plain
/// evaluator over its table (`TableReference`) is asked, for the flows of a session inside others as well.
@Suite("Review offers on random policies")
struct ReviewOfferPropertyTests {
    /// The verdict an action promises.
    static func promised(_ action: ReviewAction) -> Verdict {
        action == .stop ? .stop : .pass
    }

    /// The policy an action is asked about in. In Watch everything that is not stopped passes, so what lets through is
    /// asked in Guard.
    static func asked(_ policy: Policy, _ action: ReviewAction) -> Policy {
        var policy = policy
        if action != .stop, policy.mode == .watch {
            policy.mode = .guard
        }
        return policy
    }

    /// The verdict after an action.
    static func verdict(_ policy: Policy, _ item: ReviewItem, _ action: ReviewAction, _ bench: ReviewBench) throws
        -> Verdict
    {
        try bench.verdict(asked(policy, action), item)
    }

    /// The verdict a refused action would lead to, made all the same.
    ///
    /// Whether the next flow's destination is new is not known, so it counts as new. An entry is for good, so what a
    /// grant lets through for a time is no part of Add to scope. A Stop is asked about for the flow's own session: one
    /// around it may stop the flow by limits of its own, whether or not the action is taken.
    static func forced(_ action: ReviewAction, _ item: ReviewItem, _ bench: ReviewBench) throws -> Verdict {
        var reading = PolicyReading(bench.policy, bench.context)
        let change = try #require(item.change(action, bench.context, newID: UUID.init))
        _ = reading.make(change, by: action, for: item)
        var policy = asked(reading.policy, action)
        var bench = bench
        switch action {
        case .addToScope: policy.grants = []
        case .stop: bench.chains = bench.chains.mapValues { chain in
                SessionChain(sessions: [], leftOut: chain.leftOut, isComplete: chain.isComplete)
            }
        case .allowForSession, .allowForOneHour: break
        }
        return try bench.verdict(policy, item, isNew: true)
    }

    /// Whether the item's flow is in a session inside others, or in one of which that is not known.
    static func isInside(_ item: ReviewItem, _ context: ReviewContext) -> Bool {
        guard let session = context.current(item.record.actor).asSession else { return false }
        return session.chain != .none
    }

    @Test func `what is offered gives the verdict it names, and what is refused would not`() throws {
        var offered = 0
        var refused = 0
        // Those that let a flow of a session inside others through.
        var offeredInside = 0
        var refusedInside = 0
        for seed in FuzzRun(defaultCount: 150).seeds {
            var draw = ReviewDraw(seed: seed)
            let bench = try draw.bench()
            let context = bench.context
            let reading = PolicyReading(bench.policy, context)
            for item in bench.queue.items {
                let choices = reading.choices(for: item)
                for action in ReviewAction.allCases {
                    let note = Comment(rawValue: "seed \(seed), \(item.record.place), \(action)")
                    #expect(!choices.offers.contains(action) || choices.overruled[action] == nil, note)
                    let isInside = action != .stop && Self.isInside(item, context)
                    let result = Result { () throws(ReviewRefusal) in try bench.change(action, for: [item.id]) }
                    if let overruler = choices.overruled[action] {
                        refused += 1
                        refusedInside += isInside ? 1 : 0
                        #expect(result == .failure(.overruled([item.id: overruler])), note)
                        #expect(try Self.forced(action, item, bench) != Self.promised(action), note)
                    } else if choices.offers.contains(action) {
                        offered += 1
                        offeredInside += isInside ? 1 : 0
                        let change = try result.get()
                        #expect(change.items == [item.id], note)
                        #expect(change.policy.content != bench.policy.content, note)
                        #expect(change.ends == (action == .stop ? choices.ends : []), note)
                        #expect(try Self.verdict(change.policy, item, action, bench) == Self.promised(action), note)
                    } else if case let .success(change) = result {
                        // It is so already.
                        #expect(change.policy == bench.policy || action != .stop, note)
                        #expect(try Self.verdict(bench.policy, item, action, bench) == Self.promised(action), note)
                    } else {
                        #expect(result == .failure(.notOffered), note)
                        #expect(item.change(action, context, newID: UUID.init) == nil, note)
                    }
                }
            }
        }
        #expect(offered > 1000 && offeredInside > 300)
        #expect(refused > 300 && refusedInside > 100)
    }

    @Test func `an action on all of them decides exactly those it does something for, and undo takes it back`() throws {
        for seed in FuzzRun(defaultCount: 150).seeds {
            var draw = ReviewDraw(seed: seed)
            let start = try draw.bench()
            for action in ReviewAction.allCases {
                let note = Comment(rawValue: "seed \(seed), \(action)")
                var bench = start
                guard let change = try? bench.change(action) else { continue }
                let context = bench.context
                for item in bench.queue.items where change.items.contains(item.id) {
                    #expect(try Self.verdict(change.policy, item, action, bench) == Self.promised(action), note)
                }
                #expect(change.overruled.keys.allSatisfy { !change.items.contains($0) }, note)
                let left = try bench.take(action)
                #expect(left.map(\.item.id) == change.items, note)
                #expect(Set(bench.queue.items.map(\.id)).isDisjoint(with: change.items), note)
                #expect(bench.queue.items.count + left.count == start.queue.items.count, note)
                try bench.undo()
                // A grant that had run out goes when another is given, and ends for good with its session.
                var before = start.policy.content
                before.grants.removeAll { grant in
                    guard case let .session(root) = grant.subject.kind else { return false }
                    return !context.live.contains(root) && !bench.policy.grants.contains(grant)
                }
                #expect(bench.policy.content == before, note)
                #expect(bench.queue.items == start.queue.items, note)
            }
        }
    }
}
