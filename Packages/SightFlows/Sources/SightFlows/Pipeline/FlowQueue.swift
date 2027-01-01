// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet

/// One thing that waits to be written.
enum FlowItem: Sendable, Hashable {
    /// A change of a connection, and whose its row is just before it, or `nil` for a row of an earlier run of Sight.
    case change(FlowChange, owner: FlowOwner?)
    case signature(FlowSignature)
    case exit(FlowProcessExit)
    case gap(FlowGap)
    case session(FlowSession)
    /// A session runs in another person's login, and nothing of it is kept.
    case sessionNotKept(SessionRoot)
    /// The end of a run that an earlier run of Sight left.
    case runEnded(FlowRunProgress)

    /// The connection a change is about.
    var connection: ConnectionID? {
        if case let .signature(signature) = self {
            return signature.connection
        }
        guard case let .change(change, _) = self else { return nil }
        switch change {
        case let .opened(opening): return opening.facts.connection
        case let .updated(facts): return facts.connection
        case let .endedInsideGap(end): return end.connection
        case let .revised(revision): return revision.connection
        }
    }

    /// What a connection's first record says, or `nil` for anything else.
    var opening: FlowOpening? {
        guard case let .change(.opened(opening), _) = self else { return nil }
        return opening
    }

    /// The process whose row a first record or a revision can teach.
    var attributedProcess: FlowProcess? {
        if case let .change(.revised(revision), _) = self {
            return revision.attribution.process
        }
        return opening?.attribution.process
    }

    /// Whether it is a connection's first record and says where it goes.
    var opensWithFarEnd: Bool {
        opening.map { !$0.facts.isFarEndNotKept } ?? false
    }

    /// The process of a first record whose far end goes once that process is found to be a browser's, though the record
    /// has its final answer. What an agent's or a bot's session did has none: it stays theirs, whatever program the
    /// process runs later (`BrowserRule`). What the session was recognized by does not change either, so a session
    /// that is no browser's becomes one only by a new list, which is asked about the record itself.
    var processToClear: ProcessKey? {
        guard opensWithFarEnd, let opening, opening.attribution.actor.key.kind != .registryAgent else { return nil }
        return opening.facts.process.value
    }

    /// Whether it is a revision that does not keep the far end.
    var takesBackFarEnd: Bool {
        guard case let .change(.revised(revision), _) = self else { return false }
        return !revision.keepsFarEnd
    }

    /// Like a revision that takes a far end back, a signature must not wait for room.
    var isSignature: Bool {
        guard case .signature = self else { return false }
        return true
    }

    /// Whether what is stored of a session goes by it.
    var takesBackSession: Bool {
        guard case .sessionNotKept = self else { return false }
        return true
    }

    /// The same item with nothing in it of where its connection goes.
    func farEndNotKept() -> FlowItem {
        guard case let .change(change, owner) = self else { return self }
        switch change {
        case let .opened(opening):
            let facts = opening.facts.farEndNotKept()
            let cleared = try? FlowOpening(
                run: opening.run, facts: facts, attribution: opening.attribution, destination: facts.destination
            )
            return cleared.map { .change(.opened($0), owner: owner) } ?? self
        case let .updated(facts):
            return .change(.updated(facts.farEndNotKept()), owner: owner)
        case let .revised(revision):
            let cleared = try? FlowRevision(
                connection: revision.connection, attribution: revision.attribution, keepsFarEnd: false
            )
            return cleared.map { .change(.revised($0), owner: owner) } ?? self
        case .endedInsideGap:
            return self
        }
    }

    /// The same item once its connection is attributed otherwise: a first record says so itself, and a later one is of
    /// the row it then has.
    func attributed(to joined: FlowJoined) -> FlowItem {
        guard case let .change(change, _) = self else { return self }
        guard let opening else { return .change(change, owner: joined.owner) }
        let given = try? FlowOpening(
            run: opening.run, facts: opening.facts, attribution: joined.attribution, destination: opening.destination
        )
        return given.map { .change(.opened($0), owner: joined.owner) } ?? self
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

    /// The most far ends one batch takes back.
    private let clearings: Int

    private(set) var items: [FlowItem] = []

    /// How many of the first items are being written.
    private(set) var inFlight = 0

    /// How many the next batch takes. Less than `batch` while the one item the store refuses is looked for.
    private var next: Int

    /// A signature can sit alone at a batch boundary even before a refusal is narrowed down.
    private var retriedSignature = false

    /// The processes found to be a browser's while a first record of theirs that says where it goes is being written.
    /// Should the store not take it, it waits again and is put right then.
    private var browsers: Set<ProcessKey> = []

    init(limit: Int, batch: Int, clearings: Int = FlowLimits().clearings) {
        self.limit = limit
        self.batch = batch
        self.clearings = clearings
        next = batch
    }

    /// Whether there are enough items for a batch of their own.
    var isBatchFull: Bool {
        items.count >= batch
    }

    mutating func append(_ item: FlowItem) {
        items.append(item)
    }

    /// Takes the next batch's items, which stay until `finish`. The last far end a batch may take back ends it, and so
    /// does a session that is taken back.
    mutating func take() -> ArraySlice<FlowItem> {
        inFlight = min(next, items.count)
        var takenBack = 0
        var signed: Set<ProcessKey> = []
        for index in 0 ..< inFlight {
            // Signatures are written last. Only a later word about the same process could teach its row first.
            if case let .signature(word) = items[index] {
                signed.insert(word.process.key)
            } else if let process = items[index].attributedProcess, signed.contains(process.key) {
                inFlight = index
                break
            }
            takenBack += items[index].takesBackFarEnd || items[index].isSignature ? 1 : 0
            if takenBack == clearings || items[index].takesBackSession {
                inFlight = index + 1
                break
            }
        }
        return items[..<inFlight]
    }

    /// The items taken were written.
    mutating func finishWritten() {
        items.removeFirst(inFlight)
        retriedSignature = false
        inFlight = 0
        next = min(batch, next * 2)
        browsers = []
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
        if inFlight == 1, items.first?.isSignature == true, !retriedSignature {
            retriedSignature = true
            next = 1
            return nil
        }
        retriedSignature = false
        return inFlight == 1 ? items.removeFirst() : nil
    }

    /// Leaves out every change of a connection the store does not have.
    mutating func removeChanges(of connection: ConnectionID) {
        items.removeAll { $0.connection == connection }
    }

    // MARK: - Putting right what waits

    /// Whether a revision that does not keep a far end waits.
    var takesBackFarEnd: Bool {
        items.contains(where: \.takesBackFarEnd)
    }

    /// The connections of which something waits to be written.
    var connections: Set<ConnectionID> {
        Set(items.lazy.compactMap(\.connection))
    }

    /// The connections whose first record is being written.
    var beingOpened: Set<ConnectionID> {
        Set(items[..<inFlight].lazy.compactMap { $0.opening?.facts.connection })
    }

    /// Puts right the first records of a process that wait here, and with each the later ones of its connection, which
    /// must say what its row will say. They are found by what they say themselves, so one is found whatever else is
    /// remembered of it. What is being written stays as it is, and so do the later records of its connections.
    mutating func putRight(_ correction: FlowCorrection) -> FlowCorrected {
        var corrected = FlowCorrected()
        var given: [ConnectionID: FlowJoined] = [:]
        var takenBack: Set<ConnectionID> = []
        if correction.clearsSettled, items[..<inFlight].contains(where: { $0.processToClear == correction.process }) {
            browsers.insert(correction.process)
        }
        for index in inFlight ..< items.count {
            guard let connection = items[index].connection else { continue }
            if let opening = items[index].opening, opening.facts.process.value == correction.process {
                let isTakenBack = correction.takesBack(items[index])
                let joined = isTakenBack || correction.isFinal ? correction.answer(for: opening) : nil
                given[connection] = joined
                corrected.note(connection, isAttributed: joined != nil, isTakenBack: isTakenBack)
                if isTakenBack {
                    takenBack.insert(connection)
                }
            }
            if takenBack.contains(connection) {
                items[index] = items[index].farEndNotKept()
            }
            if let joined = given[connection] {
                items[index] = items[index].attributed(to: joined)
            }
        }
        return corrected
    }

    /// Takes where a connection goes out of its first record, and of its later ones, when a revision that also waits
    /// here does not keep it, or its process was found to be a browser's while the record was being written: what is
    /// known to be a browser's is never handed to the store. For when a write did not succeed. Gives how many it was
    /// done for that have a revision, and which have none.
    mutating func takeBackFarEnds() -> (revised: Int, settled: [ConnectionID]) {
        let revised = Set(items[inFlight...].lazy.filter(\.takesBackFarEnd).compactMap(\.connection))
        guard !revised.isEmpty || !browsers.isEmpty else { return (0, []) }
        var takenBack: Set<ConnectionID> = []
        for index in inFlight ..< items.count {
            guard let connection = items[index].connection else { continue }
            let isBrowsers = items[index].processToClear.map(browsers.contains) ?? false
            if isBrowsers || (items[index].opensWithFarEnd && revised.contains(connection)) {
                takenBack.insert(connection)
            }
            if takenBack.contains(connection) {
                items[index] = items[index].farEndNotKept()
            }
        }
        if inFlight == 0 {
            browsers = []
        }
        return (takenBack.intersection(revised).count, Array(takenBack.subtracting(revised)))
    }

    /// Changes items in place, in order. Only while nothing is being written.
    mutating func rewrite(_ body: (FlowItem) -> FlowItem) {
        for index in items.indices {
            items[index] = body(items[index])
        }
    }

    /// Forgets everything.
    mutating func clear() {
        self = FlowQueue(limit: limit, batch: batch, clearings: clearings)
    }
}
