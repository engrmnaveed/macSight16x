// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

/// What waits for the person to look over (policy-engine §9): notes, holds that ended, and stops made from a setting.
///
/// A value with no clock of its own: every call takes the moment it is made. It never waits for anybody: an item that
/// is not decided leaves for history after `longest`, or when newer ones need its place.
public struct ReviewQueue: Sendable, Equatable {
    /// The most items that wait (`docs/decisions.md` #50). One more sends an older one to history.
    public static let mostWaiting = 1000

    /// The most of them that are about one actor: a quarter, as of the holds (`HoldQueue.mostForOneActor`). Past it the
    /// actor's own oldest leaves, so one that tries a thousand hosts pushes out nobody else's.
    public static let mostForOneActor = 250

    /// How long an item waits after it was first seen, in microseconds: seven days.
    public static let longest: Int64 = 7 * 24 * 60 * 60 * PolicyTime.microsecondsPerSecond

    /// The items that wait, the first seen first.
    public private(set) var items: [ReviewItem] = []

    /// The item that waits for each key.
    private var waiting: [ReviewKey: ReviewItemID] = [:]

    /// How many wait about each actor.
    private var shares: [Share: Int] = [:]

    private var undo = ReviewUndo()

    /// How many changes were taken.
    private var turn: UInt64 = 0

    /// How often the queue view was left.
    private var view: UInt64 = 0

    /// Whose item it is, for the limit on one actor: the actor as the policy names it. Programs the policy cannot name
    /// count together, since one of them can start as many processes as it likes.
    private struct Share: Hashable {
        let owner: ActorRef?

        init(_ item: ReviewItem) {
            owner = item.record.actor.policyOwner
        }
    }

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
        return left + trim(after: item)
    }

    /// Counts a retry the filter stopped on the item that the person's answer left, or nowhere if that has gone.
    public mutating func count(_ stop: KeptStop) {
        guard let index = items.firstIndex(where: { $0.keptStopped.contains(stop.hold) }) else { return }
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

    /// Sends items to history, undecided, until no actor has more than its share and the queue is within its limit.
    private mutating func trim(after newest: ReviewItem? = nil) -> [ReviewedItem] {
        var left: [ReviewedItem] = []
        while let index = nextToLeave(after: newest) {
            left.append(ReviewedItem(item: remove(at: index), outcome: .undecided))
        }
        return left
    }

    /// The item that must leave next, or `nil` if all fit: the oldest of an actor with more than its share. When the
    /// queue itself is full, the actor whose item came gives up its own oldest, if it had one, and else the actor with
    /// the most does.
    private func nextToLeave(after newest: ReviewItem?) -> Int? {
        let most = shares.values.max() ?? 0
        if most > Self.mostForOneActor {
            return items.firstIndex { shares[Share($0), default: 0] > Self.mostForOneActor }
        }
        guard items.count > Self.mostWaiting else { return nil }
        if let newcomer = newest.map(Share.init), shares[newcomer, default: 0] > 1 {
            return items.firstIndex { Share($0) == newcomer }
        }
        return items.firstIndex { shares[Share($0)] == most }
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
        let left = shares[Share(item), default: 0] - 1
        shares[Share(item)] = left > 0 ? left : nil
        return item
    }

    private mutating func insert(_ item: ReviewItem) {
        let after = items.lastIndex { Self.isInOrder($0, item) }
        items.insert(item, at: after.map { $0 + 1 } ?? 0)
        if let key = ReviewKey(item.record) {
            waiting[key] = item.id
        }
        shares[Share(item), default: 0] += 1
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
    /// Asks for an action on these items. Nothing is read from the policy yet: see `change`.
    ///
    /// - Parameters:
    ///   - action: The action.
    ///   - ids: The items, such as those of a card or of one line.
    ///   - context: What else it is worked out from.
    ///   - newID: Gives an identifier that was never used, for each grant or scope made.
    func propose(
        _ action: ReviewAction,
        for ids: [ReviewItemID],
        _ context: ReviewContext,
        newID: () -> UUID
    ) throws(ReviewRefusal) -> ReviewProposal {
        let chosen = Set(ids)
        let parts = items.filter { chosen.contains($0.id) }.compactMap { item in
            item.change(action, context, newID: newID).map { ReviewProposal.Part(item: item.id, change: $0) }
        }
        guard !parts.isEmpty else { throw .notOffered }
        return ReviewProposal(step: .act(action, parts, view: view), context: context)
    }

    /// Asks to undo the last action, or gives `nil` if there is none to undo.
    func proposeUndo(_ context: ReviewContext) -> ReviewProposal? {
        undo.last.map { ReviewProposal(step: .undo($0.number), context: context) }
    }

    /// Works out what a proposal does to the policy in force, when the caller is about to store it. So whatever the
    /// person changed since they asked, a pause above all, stays as they left it.
    ///
    /// An item is decided only if the policy that results gives its flow the verdict the action names. The change says
    /// what overrules the others, and if none is left it is refused. Undo takes back what its action did and nothing
    /// else, so what changed since stays; the policy's generation goes on rising.
    func change(_ inForce: Policy, by proposal: ReviewProposal) throws(ReviewRefusal) -> ReviewChange {
        switch proposal.step {
        case let .act(action, parts, view):
            return try act(action, parts, proposal.context, on: inForce, view: view)
        case let .undo(number):
            guard let last = undo.last, last.number == number else { throw .outOfDate }
            var policy = inForce
            policy.takeBack(last.edits, live: proposal.context.live)
            if policy != inForce {
                policy.generation &+= 1
            }
            return ReviewChange(
                policy: policy, items: last.items.map(\.id), overruled: [:], allowed: [], ends: [], pauses: [],
                step: .undo(last.items), base: inForce, turn: turn
            )
        }
    }

    /// Takes a change whose policy was stored, and gives the items that leave for history: those decided, or those that
    /// the ones brought back took the place of. The caller takes the items of an undo out of history again.
    ///
    /// It refuses, and changes nothing, if another change was taken since this one was worked out (`outOfDate`): the
    /// policy stored for this one may then lack what that one did.
    @discardableResult
    mutating func accept(_ change: ReviewChange) throws(ReviewRefusal) -> [ReviewedItem] {
        guard change.turn == turn else { throw .outOfDate }
        turn &+= 1
        switch change.step {
        case let .act(action, edits, openView):
            // An item whose time was over meanwhile has left already.
            let decided = change.items.compactMap { id in
                items.firstIndex { $0.id == id }.map { remove(at: $0) }
            }
            if openView == view {
                undo.add(action, edits, decided)
            }
            return decided.map { ReviewedItem(item: $0, outcome: .decided(action)) }
        case let .undo(undone):
            // Already forgotten if the view was left since.
            undo.removeLast()
            return bringBack(undone) + trim()
        }
    }

    /// What the last action decided, for the Undo bar, or nothing if there is none to undo.
    var lastDecided: [ReviewedItem] {
        guard let last = undo.last else { return [] }
        return last.items.map { ReviewedItem(item: $0, outcome: .decided(last.action)) }
    }

    /// Ends Undo: the person left the queue view, and what they decided stands.
    mutating func leaveView() {
        view &+= 1
        undo.clear()
    }

    /// Puts items back, each taking in the one that came for the same program and destination since, which leaves.
    private mutating func bringBack(_ undone: [ReviewItem]) -> [ReviewedItem] {
        var left: [ReviewedItem] = []
        for item in undone {
            var back = item
            if let index = index(of: item) {
                let since = remove(at: index)
                back.absorb(since)
                left.append(ReviewedItem(item: since, outcome: .joined(back.id)))
            }
            insert(back)
        }
        return left
    }

    /// Works out an action on the policy in force. One item's change can bear on another's flow, so all are made
    /// together and every flow is judged on the result. If some do not get the verdict, it is done again without them.
    private func act(
        _ action: ReviewAction,
        _ parts: [ReviewProposal.Part],
        _ context: ReviewContext,
        on inForce: Policy,
        view: UInt64
    ) throws(ReviewRefusal) -> ReviewChange {
        let before = PolicyReading(inForce, context)
        let changes = Dictionary(parts.map { ($0.item, $0.change) }) { first, _ in first }
        var chosen = items.filter { changes[$0.id] != nil }
        // What is so for good already is decided, and nothing is added to the policy for it.
        let settled = Set(chosen.filter { before.isLasting(action, for: $0) }.map(\.id))
        var overruled: [ReviewItemID: ReviewOverruler] = [:]
        while !chosen.isEmpty {
            var after = before
            var edits: [PolicyEdit] = []
            for item in chosen where !settled.contains(item.id) {
                guard let change = changes[item.id], !Self.gave(change, in: edits) else { continue }
                edits += after.make(change, by: action, for: item)
            }
            let kept = chosen.filter { item in
                let standing = after.standing(of: action, for: item)
                if case let .overruled(overruler) = standing {
                    overruled[item.id] = overruler
                }
                return standing == .inEffect
            }
            guard kept.count == chosen.count else {
                chosen = kept
                continue
            }
            if !edits.isEmpty {
                after.policy.generation &+= 1
            }
            let allowed = action == .stop ? [] : chosen.flatMap { item in
                changes[item.id].map(item.asRemembered) ?? []
            }
            return ReviewChange(
                policy: after.policy, items: chosen.map(\.id), overruled: overruled, allowed: allowed,
                ends: edits.liveGrantsEnded(at: context.moment),
                pauses: chosen.flatMap { after.pauses(of: $0.record.actor) }.eachOnce(),
                step: .act(action, edits, view: view), base: inForce, turn: turn
            )
        }
        throw overruled.isEmpty ? .notOffered : .overruled(overruled)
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
