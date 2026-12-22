// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

/// What waits for the person to look over (policy-engine §9): notes, holds that ended, and stops made from a setting.
///
/// A value with no clock of its own: every call takes the moment it is made. It never waits for anybody: an item that
/// is not decided leaves for history after `longest`, or when `mostWaiting` newer ones wait.
public struct ReviewQueue: Sendable, Equatable {
    /// The most items that wait (`docs/decisions.md` #50). One more sends the oldest to history.
    public static let mostWaiting = 1000

    /// How long an item waits after it was first seen, in microseconds: seven days.
    public static let longest: Int64 = 7 * 24 * 60 * 60 * PolicyTime.microsecondsPerSecond

    /// The most actions that can be undone. Past it the oldest can no longer be.
    public static let mostUndone = 100

    /// An action that can still be undone.
    private struct Done: Equatable {
        let action: ReviewAction
        let edits: [PolicyEdit]
        let items: [ReviewItem]
    }

    /// The items that wait, the first seen first.
    public private(set) var items: [ReviewItem] = []

    /// The item that waits for each key.
    private var waiting: [ReviewKey: ReviewItemID] = [:]

    private var done: [Done] = []

    /// How many proposals were taken.
    private var turn: UInt64 = 0

    /// How often the queue view was left.
    private var view: UInt64 = 0

    /// Makes a queue of the items that waited when it was stored. An item given twice is taken once. If there are too
    /// many, or the time of some is over, the next `add` gives those back.
    public init(_ items: [ReviewItem] = []) {
        var taken: Set<ReviewItemID> = []
        for item in items where item.place == .queue && taken.insert(item.id).inserted {
            insert(item)
        }
    }

    // MARK: What comes in and what leaves

    /// Takes in an item, and gives the items that leave for history. A repeat joins the item that waits for the same
    /// program and destination, which then says what happened last and is no younger for it. What the person's own
    /// command stopped goes straight to history.
    public mutating func add(_ item: ReviewItem) -> [ReviewedItem] {
        guard item.place == .queue else { return [ReviewedItem(item: item, outcome: .personsCommand)] }
        let left = expire(at: item.lastSeen)
        if let index = index(of: item) {
            var waiting = remove(at: index)
            waiting.absorb(item)
            insert(waiting)
        } else {
            insert(item)
        }
        return left + trim()
    }

    /// Counts a retry the filter stopped on the item that the person's answer left. If that has gone, nothing counts
    /// it.
    public mutating func count(_ stop: KeptStop) {
        guard let index = items.firstIndex(where: { $0.hold == stop.hold }) else { return }
        items[index].count(stop)
    }

    /// Gives the items whose time is over, undecided.
    public mutating func expire(at now: PolicyTime) -> [ReviewedItem] {
        var left: [ReviewedItem] = []
        while let next = nextExpiry, next <= now {
            left.append(ReviewedItem(item: remove(at: 0), outcome: .undecided))
        }
        return left
    }

    /// When the next item's time is over, or `nil` if none waits.
    public var nextExpiry: PolicyTime? {
        items.first?.firstSeen.adding(microseconds: Self.longest)
    }

    private mutating func trim() -> [ReviewedItem] {
        var left: [ReviewedItem] = []
        while items.count > Self.mostWaiting {
            left.append(ReviewedItem(item: remove(at: 0), outcome: .undecided))
        }
        return left
    }

    // MARK: Keeping them in order

    /// The place of the item that waits for the same program and destination, if one does.
    private func index(of item: ReviewItem) -> Int? {
        guard let key = ReviewKey(item.record), let id = waiting[key] else { return nil }
        return items.lastIndex { $0.id == id }
    }

    private mutating func remove(at index: Int) -> ReviewItem {
        let item = items.remove(at: index)
        if let key = ReviewKey(item.record), waiting[key] == item.id {
            waiting[key] = nil
        }
        return item
    }

    private mutating func insert(_ item: ReviewItem) {
        let after = items.lastIndex { Self.isInOrder($0, item) }
        items.insert(item, at: after.map { $0 + 1 } ?? 0)
        if let key = ReviewKey(item.record) {
            waiting[key] = item.id
        }
    }

    /// The first seen first, and of two seen together one fixed order.
    private static func isInOrder(_ first: ReviewItem, _ second: ReviewItem) -> Bool {
        first.firstSeen == second.firstSeen
            ? first.id.rawValue.uuidString <= second.id.rawValue.uuidString
            : first.firstSeen < second.firstSeen
    }
}

// MARK: Actions and Undo

public extension ReviewQueue {
    /// Works out what an action on these items would do to a policy. It decides the items that offer the action and
    /// leaves the others.
    ///
    /// - Parameters:
    ///   - action: The action.
    ///   - ids: The items, such as those of a card or of one line.
    ///   - policy: The policy in effect.
    ///   - context: What else it is worked out from.
    ///   - newID: Gives an identifier that was never used, for each grant or scope made.
    func propose(
        _ action: ReviewAction,
        for ids: [ReviewItemID],
        in policy: Policy,
        _ context: ReviewContext,
        newID: () -> UUID
    ) throws(ReviewRefusal) -> ReviewProposal {
        let chosen = Set(ids)
        var changed = policy
        var edits: [PolicyEdit] = []
        var decided: [ReviewItemID] = []
        var allowed: [PolicyChange] = []
        for item in items where chosen.contains(item.id) && item.offers(live: context.live).contains(action) {
            guard let change = item.change(action, context, newID: newID) else { continue }
            if !Self.gave(change, in: edits) {
                edits += changed.make(change)
            }
            if action == .stop, case let .addition(addition) = change {
                let stopped = changed
                edits += changed.endGrants {
                    context.reaches(addition, $0, in: stopped) && item.isReached(by: $0, with: context.compiler)
                }
            } else {
                allowed.append(item.byHost(change))
            }
            decided.append(item.id)
        }
        guard !decided.isEmpty else { throw .notOffered }
        if !edits.isEmpty {
            changed.generation &+= 1
        }
        return ReviewProposal(
            policy: changed, items: decided, allowed: allowed, step: .act(action, edits, view: view), turn: turn
        )
    }

    /// Works out what undoing the last action would do to a policy, or `nil` if there is none to undo. It takes back
    /// what that action did and nothing else, so what changed since stays; the policy's generation goes on rising.
    func proposeUndo(in policy: Policy, live: Set<SessionRoot>) -> ReviewProposal? {
        guard let last = done.last else { return nil }
        var changed = policy
        changed.takeBack(last.edits, live: live)
        if changed != policy {
            changed.generation &+= 1
        }
        return ReviewProposal(
            policy: changed, items: last.items.map(\.id), allowed: [], step: .undo(last.items), turn: turn
        )
    }

    /// Takes a proposal whose policy was saved, and gives the items that leave for history: those decided, or those
    /// that the ones brought back took the place of. The caller takes the items of an undo out of history again. A
    /// proposal made before another was taken is out of date and changes nothing.
    @discardableResult
    mutating func accept(_ proposal: ReviewProposal) -> [ReviewedItem] {
        guard proposal.turn == turn else { return [] }
        turn &+= 1
        switch proposal.step {
        case let .act(action, edits, openView):
            let decided = proposal.items.compactMap { id in
                items.firstIndex { $0.id == id }.map { remove(at: $0) }
            }
            if openView == view {
                done.append(Done(action: action, edits: edits, items: decided))
            }
            if done.count > Self.mostUndone {
                done.removeFirst()
            }
            return decided.map { ReviewedItem(item: $0, outcome: .decided(action)) }
        case let .undo(undone):
            // Already forgotten if the view was left since.
            _ = done.popLast()
            for item in undone {
                var back = item
                if let index = index(of: item) {
                    back.absorb(remove(at: index))
                }
                insert(back)
            }
            return trim()
        }
    }

    /// What the last action decided, for the Undo bar, or nothing if there is none to undo.
    var lastDecided: [ReviewedItem] {
        guard let last = done.last else { return [] }
        return last.items.map { ReviewedItem(item: $0, outcome: .decided(last.action)) }
    }

    /// Ends Undo: the person left the queue view, and what they decided stands.
    mutating func leaveView() {
        view &+= 1
        done = []
    }

    /// Whether these edits already gave the subject of a change the same permission.
    private static func gave(_ change: PolicyChange, in edits: [PolicyEdit]) -> Bool {
        guard case let .grant(grant) = change else { return false }
        return edits.contains { edit in
            guard case let .gave(given) = edit else { return false }
            return given.subject == grant.subject && given.destination == grant.destination
        }
    }
}
