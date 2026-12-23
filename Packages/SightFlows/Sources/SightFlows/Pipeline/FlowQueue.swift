// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// One thing that waits to be written.
enum FlowItem: Sendable, Hashable {
    /// A change of a connection, and the actor its row has just before it, or `nil` for a row of an earlier run of
    /// Sight.
    case change(FlowChange, actor: ActorKey?)
    case exit(FlowProcessExit)
    case gap(FlowGap)
    case session(FlowSession)
    /// The end of a run that an earlier run of Sight left.
    case runEnded(FlowRunProgress)

    /// The connection a change is about.
    var connection: ConnectionID? {
        guard case let .change(change, _) = self else { return nil }
        switch change {
        case let .opened(opening): return opening.facts.connection
        case let .updated(facts): return facts.connection
        case let .endedInsideGap(end): return end.connection
        case let .revised(revision): return revision.connection
        }
    }
}

extension FlowItem: RedactedPrinting {
    /// A fixed placeholder. Nothing observed is printed.
    static let placeholder = "<flow item>"
}

/// What waits to be written, in the order it was met. Nothing leaves it before the store has it: a batch is its first
/// items, which stay until the store has answered.
struct FlowQueue: Sendable {
    /// The most it holds.
    let limit: Int

    /// The most one batch takes.
    private let batch: Int

    private(set) var items: [FlowItem] = []

    /// How many of the first items are being written.
    private(set) var inFlight = 0

    /// How many the next batch takes. Less than `batch` while the one item the store refuses is looked for.
    private var next: Int

    init(limit: Int, batch: Int) {
        self.limit = limit
        self.batch = batch
        next = batch
    }

    /// Whether there are enough items for a batch of their own.
    var isBatchFull: Bool {
        items.count >= batch
    }

    mutating func append(_ item: FlowItem) {
        items.append(item)
    }

    /// Takes the next batch's items, which stay until `finish`.
    mutating func take() -> ArraySlice<FlowItem> {
        inFlight = min(next, items.count)
        return items[..<inFlight]
    }

    /// The items taken were written.
    mutating func finishWritten() {
        items.removeFirst(inFlight)
        inFlight = 0
        next = min(batch, next * 2)
    }

    /// The write failed, and nothing was kept: all is written again later.
    mutating func finishFailed() {
        inFlight = 0
    }

    /// The store refused the items taken, and would again. The next batch is the first half of them, until the one it
    /// refuses is alone; that one is left out, and given back.
    mutating func finishRefused() -> FlowItem? {
        defer { inFlight = 0 }
        guard inFlight <= 1 else {
            next = inFlight / 2
            return nil
        }
        return inFlight == 1 ? items.removeFirst() : nil
    }

    /// Leaves out every change of a connection the store does not have.
    mutating func removeChanges(of connection: ConnectionID) {
        items.removeAll { $0.connection == connection }
    }

    /// Changes items in place, in order. Only while nothing is being written.
    mutating func rewrite(_ body: (FlowItem) -> FlowItem) {
        for index in items.indices {
            items[index] = body(items[index])
        }
    }

    /// Forgets everything.
    mutating func clear() {
        self = FlowQueue(limit: limit, batch: batch)
    }
}
