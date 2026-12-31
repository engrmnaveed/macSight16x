// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet

/// The flow pipeline without its tasks: everything it decides, as one value that is told what happened and when.
///
/// `FlowPipeline` reads the streams, asks the session seam and calls the store, and tells this what came of each. It
/// never waits and reads no clock, so a test plays any order of events through it, one at a time.
///
/// **What it promises.** A connection waits in memory until it is known whether it is a browser's, and only then goes
/// to the store (`BrowserRule`). A run is never said to be read past something the store does not have. Nothing leaves
/// the queue before the store has it. When there is no room for more, it stops reading, and the provider's own way of
/// falling behind says what was missed.
struct FlowCore: Sendable {
    /// Something to apply in turn, once there is room for what it adds.
    enum Effect: Sendable {
        /// A row that is ready.
        case item(FlowItem)
        /// A record of an opening or a resync.
        case record(ObservedConnection, ConnectionProviderID)
        /// A connection of the run under way that a resync left out.
        case endInsideGap(ConnectionID, FlowEndInsideGap)
        /// All of an opening or a resync was applied: how far the stream is now read, and the latest look.
        case reached(ConnectionProviderID, Date, look: Date?)
    }

    let limits: FlowLimits

    /// What the app hands in, and may change while the pipeline runs: the agents and the browsers.
    var joiner: FlowJoiner

    /// The providers, in the order they take turns. No order that a dictionary or a set happens to have decides what is
    /// written first, so that the same events always make the same batches.
    let sources: [ConnectionProviderID]

    // What it holds.
    var lanes: [ConnectionProviderID: FlowLane]
    var sessions: SessionBook
    var waiting = FlowWaiting()
    var open = FlowOpenMap()
    /// Connections that are over and were handed over with their far end on an answer that is still provisional.
    var ended: FlowEndedList
    var asks = FlowAsks()
    var queue: FlowQueue
    var tail: BrowserTail
    /// What an opening or a resync still has to apply, from `nextEffect` on. No provider is read meanwhile.
    var effects: [Effect] = []
    var nextEffect = 0
    /// The last check for an exit can also be the first to read a signature, even for a connection whose
    /// place was left out. One per process, bounded by `limits.held`.
    struct ExitCheck: Sendable {
        let unsigned: ConnectionID?
    }

    var exitChecks: [ProcessKey: ExitCheck] = [:]

    // Where the writing stands.

    /// When Sight started, in the store's time.
    let appStarted: Date
    /// Whether the store has yet to be told the list of browsers in use. Nothing is written before it has.
    var owesScrub = true
    /// How often in a row the store could not clear by the list in use.
    var scrubsFailed = 0
    /// What the last run of Sight left, once the store has said.
    var leftovers: FlowLeftovers?
    /// The step the store is working on.
    var isStepUnderWay = false
    /// No step is taken before this, after one that failed.
    var retryAt: Duration?
    /// Held batches keep their place while openings and clearings can still go through.
    var isBatchHeld = false
    var nextCommit: Duration
    var isCommitDue = false
    /// Whether a commit was asked for while a batch was written that had not all that waited, so that the rest is not
    /// left for the regular one.
    var isCommitAsked = false
    /// Whether the providers are to be asked for their counts.
    var isPollDue = false
    /// The store's minute of the last commit that said how far each run was read.
    var committedMinute: Int64?
    /// Whether the batch being written was all that waited, and so says how far each run was read.
    var isBatchWhole = false
    /// Whether the store refused a batch and what it refused is not found yet: what is said about runs then goes in a
    /// batch of its own, so that it can be told.
    var isSeekingRefused = false
    /// Whether the pipeline is stopping: everything held is written, and a failure is not tried again.
    var isQuitting = false

    var counts = FlowCounts()

    /// Makes a pipeline that has read nothing yet. Sight started with it where no earlier moment is given.
    init(
        sources: [ConnectionProviderID],
        sessions: ConnectionProviderID,
        personUserID: UInt32,
        browsers: BrowserList,
        agents: FlowAgents,
        limits: FlowLimits = FlowLimits(),
        appStarted: Date? = nil,
        at moment: FlowMoment
    ) {
        self.limits = limits
        self.appStarted = appStarted ?? moment.store
        joiner = FlowJoiner(personUserID: personUserID, agents: agents, browsers: browsers)
        lanes = Dictionary(
            sources.map { ($0, FlowLane(subscribed: moment.store)) },
            uniquingKeysWith: { first, _ in first }
        )
        self.sources = lanes.keys.sorted { $0.rawValue < $1.rawValue }
        self.sessions = SessionBook(source: sessions, personUserID: personUserID)
        ended = FlowEndedList(limit: limits.ended)
        queue = FlowQueue(limit: limits.queue, batch: limits.batch, clearings: limits.clearings)
        tail = BrowserTail(endedLimit: limits.recentFarEnds)
        nextCommit = moment.elapsed + limits.commitEvery
    }

    /// The list of browsers in use. There is one, for who a connection is attributed to and for whether where it goes
    /// is kept.
    var browsers: BrowserList {
        joiner.browsers
    }

    // MARK: - Room

    /// How many more changes fit in the queue. Two are kept free for each connection that waits, its first record and
    /// an end inside a gap, so that it can always be written. A late signature or a revision taking a far end back
    /// can take it below zero, once each per connection handed over.
    var room: Int {
        limits.queue - queue.items.count - 2 * waiting.count
    }

    /// Whether a provider's next event may be read. While an opening or a resync is read nothing is added to the
    /// queue; it is applied afterwards, as there is room. Until one is applied no other is read, or a stream that ends
    /// again and again while the store takes nothing would pile them up.
    func canRead(_ source: ConnectionProviderID) -> Bool {
        guard nextEffect == effects.count else { return false }
        return switch lanes[source]?.phase {
        case .notSubscribed, .restating: true
        case .live: room >= 2
        case .awaitingRun, .givenUp, nil: false
        }
    }

    /// Whether nothing of a provider can be stored, so that it need not be read.
    func isGivenUp(_ source: ConnectionProviderID) -> Bool {
        lanes[source]?.phase == .givenUp
    }

    /// Whether the store knows the run of every provider, but for one it refused, and all that the last run of Sight
    /// left has its end in the queue at least.
    var isOpen: Bool {
        leftovers != nil && nextEffect == effects.count
            && lanes.values.allSatisfy { $0.run != nil || $0.phase == .givenUp }
    }

    /// Whether the session feed's next event may be read: not before what the last run of Sight left is known, since
    /// the feed's opening says which of its sessions still go on.
    var canReadSessions: Bool {
        leftovers != nil && room >= sessions.mostItems
    }

    /// Notes that a stream is not read for now, when that is for want of room.
    mutating func notePause() {
        if room < max(2, sessions.mostItems) {
            counts.pauses += 1
        }
    }

    // MARK: - Time

    /// Does what has come due: connections held too long, what still waits to be applied, and the regular commit.
    mutating func settle(at moment: FlowMoment) {
        while let oldest = waiting.oldest, oldest.since + limits.hold <= moment.elapsed {
            write(oldest.facts.connection, unsettledFor: .timeLimit, at: moment)
        }
        applyEffects(at: moment)
        settleTail(at: moment)
        if let retryAt, retryAt <= moment.elapsed {
            self.retryAt = nil
        }
        if nextCommit <= moment.elapsed {
            nextCommit = moment.elapsed + limits.commitEvery
            isPollDue = true
            letGoOfEnded(at: moment)
            isCommitDue = isCommitDue || hasNews(at: moment)
        }
    }

    /// Has what waits written now, and not at the next regular commit.
    mutating func commitNow(at moment: FlowMoment) {
        guard hasNews(at: moment) else { return }
        isCommitDue = true
        isCommitAsked = queue.items.count > queue.inFlight
    }

    /// Drops the recent far ends whose ten minutes are over.
    mutating func settleTail(at moment: FlowMoment) {
        tail.expire(at: moment.elapsed)
    }

    /// When something next comes due, for the timer.
    var nextDue: Duration {
        [waiting.oldest.map { $0.since + limits.hold }, asks.nextDue, tail.nextExpiry, retryAt]
            .compactMap(\.self).reduce(nextCommit, min)
    }

    // MARK: - Effects

    /// Whether the next effect has room: in the queue, and, for a connection that will be held, among those. Unlike a
    /// new connection of a stream that is read, one that an opening restates can wait, so it never costs an older one
    /// its place.
    private var hasRoomForEffect: Bool {
        guard nextEffect < effects.count, room >= 2 else { return false }
        guard case let .record(record, _) = effects[nextEffect] else { return true }
        return waiting.count < limits.held || waiting[record.id] != nil || open[record.id] != nil
    }

    /// Applies what an opening or a resync left to do, as far as there is room.
    mutating func applyEffects(at moment: FlowMoment) {
        while hasRoomForEffect {
            let effect = effects[nextEffect]
            nextEffect += 1
            switch effect {
            case let .item(item):
                queue.append(item)
            case let .record(record, source):
                take(record, from: source, mayBegin: record.end == nil, at: moment)
            case let .endInsideGap(connection, end):
                endInsideGap(connection, end, at: moment)
            case let .reached(source, time, look):
                lanes[source]?.reached = time
                lanes[source]?.latestLook = look
            }
        }
        if nextEffect == effects.count, nextEffect > 0 {
            effects = []
            nextEffect = 0
        }
    }
}
