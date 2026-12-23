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

    /// Whether it is a connection's first record and says where it goes.
    var opensWithFarEnd: Bool {
        guard case let .change(.opened(opening), _) = self else { return false }
        return !opening.facts.isFarEndNotKept
    }

    /// Whether it is a revision that does not keep the far end.
    var takesBackFarEnd: Bool {
        guard case let .change(.revised(revision), _) = self else { return false }
        return !revision.keepsFarEnd
    }

    /// The same item with nothing in it of where its connection goes.
    func farEndNotKept() -> FlowItem {
        guard case let .change(change, actor) = self else { return self }
        switch change {
        case let .opened(opening):
            let facts = opening.facts.farEndNotKept()
            let cleared = try? FlowOpening(
                run: opening.run, facts: facts, attribution: opening.attribution, destination: facts.destination
            )
            return cleared.map { .change(.opened($0), actor: actor) } ?? self
        case let .updated(facts):
            return .change(.updated(facts.farEndNotKept()), actor: actor)
        case let .revised(revision):
            let cleared = try? FlowRevision(
                connection: revision.connection, attribution: revision.attribution, keepsFarEnd: false
            )
            return cleared.map { .change(.revised($0), actor: actor) } ?? self
        case .endedInsideGap:
            return self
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

    /// Takes where a connection goes out of its first record, and of its later ones, when a revision that also waits
    /// here does not keep it: what is known to be a browser's is never handed to the store. What is being written stays
    /// as it is, and with it the later records of its connections, which must say what their row says; if the store
    /// does not take it, this is called again. Gives how many connections it was done for.
    mutating func takeBackFarEnds() -> Int {
        let revised = Set(items[inFlight...].lazy.filter(\.takesBackFarEnd).compactMap(\.connection))
        guard !revised.isEmpty else { return 0 }
        var takenBack: Set<ConnectionID> = []
        for index in inFlight ..< items.count {
            guard let connection = items[index].connection, revised.contains(connection) else { continue }
            if items[index].opensWithFarEnd {
                takenBack.insert(connection)
            }
            if takenBack.contains(connection) {
                items[index] = items[index].farEndNotKept()
            }
        }
        return takenBack.count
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
