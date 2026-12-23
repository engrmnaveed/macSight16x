// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// On random policies, an action does what it is offered for: the policy that results is compiled, and the plain
/// evaluator over its table (`TableReference`) is asked. That one reads no rule or grant for an enclosing session, so
/// what lets through is asked only for flows of a session inside no other; a stop is asked for all.
@Suite("Review offers on random policies")
struct ReviewOfferPropertyTests {
    /// The verdict an action promises.
    static func promised(_ action: ReviewAction) -> Verdict {
        action == .stop ? .stop : .pass
    }

    /// The verdict after an action. In Watch everything that is not stopped passes, so what lets through is asked in
    /// Guard.
    static func verdict(_ policy: Policy, _ item: ReviewItem, _ action: ReviewAction, _ bench: ReviewBench) throws
        -> Verdict
    {
        var policy = policy
        if action != .stop, policy.mode == .watch {
            policy.mode = .guard
        }
        return try bench.verdict(policy, item)
    }

    /// Whether the item's flow is held to nobody's limits but its own, and that is known.
    static func isAlone(_ item: ReviewItem, _ context: ReviewContext) -> Bool {
        guard let session = context.current(item.record.actor).asSession else { return true }
        return session.chain == .none
    }

    @Test func `what is offered gives the verdict it names, and what is refused would not`() throws {
        var offered = 0
        var refused = 0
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
                    let result = Result { () throws(ReviewRefusal) in try bench.change(action, for: [item.id]) }
                    if let overruler = choices.overruled[action] {
                        refused += 1
                        #expect(result == .failure(.overruled([item.id: overruler])), note)
                        guard action == .stop else { continue }
                        // Made all the same, it would stop nothing.
                        var forced = reading
                        let change = try #require(item.change(action, context, newID: UUID.init))
                        _ = forced.make(change, by: action, for: item)
                        #expect(try bench.verdict(forced.policy, item) != .stop, note)
                    } else if choices.offers.contains(action) {
                        offered += 1
                        let change = try result.get()
                        #expect(change.items == [item.id], note)
                        #expect(change.policy.content != bench.policy.content, note)
                        #expect(change.ends == (action == .stop ? choices.ends : []), note)
                        guard action == .stop || Self.isAlone(item, context) else { continue }
                        #expect(try Self.verdict(change.policy, item, action, bench) == Self.promised(action), note)
                    } else if case let .success(change) = result {
                        // It is so already.
                        #expect(change.policy == bench.policy || action != .stop, note)
                        guard Self.isAlone(item, context) else { continue }
                        #expect(try Self.verdict(bench.policy, item, action, bench) == Self.promised(action), note)
                    } else {
                        #expect(result == .failure(.notOffered), note)
                        #expect(item.change(action, context, newID: UUID.init) == nil, note)
                    }
                }
            }
        }
        #expect(offered > 1000)
        #expect(refused > 300)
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
                    guard action == .stop || Self.isAlone(item, context) else { continue }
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
