// SPDX-License-Identifier: Apache-2.0

/// The actions on the review queue that can still be undone, the last one last.
struct ReviewUndo: Sendable, Equatable {
    /// The most actions kept.
    static let mostActions = 100

    /// The most items kept, over all of them: as many as can wait, so the last action can always be undone.
    static let mostItems = ReviewQueue.mostWaiting

    /// An action, what it did to the policy and the items it decided.
    struct Done: Equatable {
        let number: UInt64
        let action: ReviewAction
        let edits: [PolicyEdit]
        let items: [ReviewItem]
    }

    private var done: [Done] = []
    private var next: UInt64 = 0

    /// The last action, or `nil` if there is none to undo.
    var last: Done? {
        done.last
    }

    /// How many items each action decided, the oldest action first.
    var keptItems: [Int] {
        done.map(\.items.count)
    }

    /// Keeps an action, and forgets the oldest ones past either limit.
    mutating func add(_ action: ReviewAction, _ edits: [PolicyEdit], _ items: [ReviewItem]) {
        done.append(Done(number: next, action: action, edits: edits, items: items))
        next &+= 1
        while done.count > Self.mostActions || (done.count > 1 && keptItems.reduce(0, +) > Self.mostItems) {
            done.removeFirst()
        }
    }

    /// Forgets the last action: it was undone.
    mutating func removeLast() {
        _ = done.popLast()
    }

    /// Forgets them all. A number is never given twice.
    mutating func clear() {
        done = []
    }
}
