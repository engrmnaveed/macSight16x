// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

/// Everything the session service decides, as a pure value: the engine, what was published, each reader's buffer, and
/// the agent processes the provider is asked to watch (actors-and-agents §4, "The seam").
///
/// It reads nothing but the process events and the calls of its owner, the `SessionService` actor, which owns the
/// subscription to the provider, the clock and the readers' tasks.
///
/// - **Process events** go to the engine as they come. Outside a run, each step publishes what changed. A gap of the
///   provider is passed on after what the moment before it settled, then what it changed; a gap that starts a resync
///   is held with the provider's resync, and once the engine has worked the resync out the gap, a resync of every
///   reader and the marker are published together, so that a reader is never left inside a run between two calls.
/// - **A second opening** (`beginOpening(after:)`) settles what it can, then publishes nothing until the engine says
///   the new opening is worked out, which may be after its marker: then a gap with the owner's reason, from the last
///   moment published to the engine's latest, and what changed.
/// - **Runs** end when the engine says so (`SessionEngine.isInRun`), never at a marker by assumption.
/// - **Readers** each have a buffer of at most `bufferLimit` events (`SessionReaderBuffer`).
struct SessionSeam<Recognizer: SessionAgentRecognizer>: Sendable {
    /// The engine, as of the latest event.
    private(set) var engine: SessionEngine<Recognizer>
    /// What the readers were told.
    private(set) var publisher = SessionPublisher()
    /// The agent processes of the sessions going on.
    private(set) var focus = SessionFocus()
    /// The most events a reader's buffer holds.
    let bufferLimit: Int
    /// Whether a screen that shows sessions or processes is watching.
    var isWatched = false

    private var readers: [UInt64: SessionReaderBuffer] = [:]
    /// The provider's gaps inside a resync under way, published with it at its marker.
    private var heldGaps: [ObservationGap] = []
    /// A second opening under way: the owner's reason, and the moment its gap starts.
    private var reopening: (reason: GapReason, from: Date?)?
    private var resubscriptions = 0
    private var readersFellBehind = 0

    /// Makes the seam of an engine that has taken nothing yet.
    init(engine: SessionEngine<Recognizer>, bufferLimit: Int = ProviderStream.bufferLimit) {
        self.engine = engine
        self.bufferLimit = bufferLimit
    }

    /// Forgets every process, session, answer, gap and reader, and begins again at `began` with the opening of a new
    /// stream, as a seam made then would. Whether a screen watches stays, and the changes of the snapshot are counted
    /// on, so that none taken after this has the count of one taken before.
    mutating func startOver(with recognizer: Recognizer, at began: Date) {
        var seam = SessionSeam(
            engine: engine.startedOver(recognizer: recognizer, began: began),
            bufferLimit: bufferLimit
        )
        seam.isWatched = isWatched
        seam.publisher = SessionPublisher(changeCount: publisher.changeCount + 1)
        self = seam
    }

    /// The attention to ask of the process provider: whether a screen is watching, and the agent processes of the
    /// sessions going on.
    var attention: Attention {
        Attention(isWatched: isWatched, focus: focus.focus(in: engine.sessions))
    }

    /// Whether a run is under way, the opening, a resync of the provider or a second opening: nothing is published
    /// until the engine says it has ended.
    var isInRun: Bool {
        engine.isInRun || reopening != nil
    }
}

// MARK: - The process stream

extension SessionSeam {
    /// Takes the provider's next event.
    ///
    /// A run ends when the engine says so (`SessionEngine.isInRun`), which may be after its marker: the seam never
    /// assumes the engine has worked a run out when the marker arrives, and publishes nothing for it until then.
    mutating func apply(_ event: ProcessEvent) {
        let wasInRun = isInRun
        if !wasInRun, case let .gap(gap) = event {
            take(gap)
            return
        }
        if wasInRun, reopening == nil, case let .gap(gap) = event {
            heldGaps.append(gap)
        }
        let wasReopening = reopening != nil
        engine.apply(event)
        if wasReopening, !engine.isInRun, event != .resynchronized {
            // With a provider that has exact times the engine reads a second opening at the new stream's first event
            // after the marker, before it takes that event, which is news of the moment it begins.
            finishRunIfOver()
            focus.note(event, inRun: false)
            return
        }
        focus.note(event, inRun: wasInRun || engine.isInRun)
        if wasInRun {
            finishRunIfOver()
        } else if !engine.isInRun {
            publishStep(everythingResolved: event == .resynchronized)
        }
    }

    /// Ends the moment under way, when the stream has gone quiet: no event of that moment can still come. The engine
    /// is told inside a run too, and decides what that means there.
    mutating func settle() {
        let wasInRun = isInRun
        engine.settle()
        if wasInRun {
            finishRunIfOver()
        } else {
            publishStep(everythingResolved: true)
        }
    }

    /// Changes the recognizer. What it changes is published at once, unless a run is under way. From a change of file
    /// until it has settled the snapshot does not say that the first pass is over, in a run too.
    mutating func replaceRecognizer(_ recognizer: Recognizer) {
        let changed = recognizer.fullIdentity != engine.recognizer.fullIdentity
        engine.replaceRecognizer(recognizer)
        if changed {
            focus.noteEveryProcessRestated()
        }
        if isInRun {
            publisher.noteFirstPass(isOver: engine.isFirstPassOver)
        } else {
            publishStep(everythingResolved: false)
        }
    }

    /// Notes that observing has stopped and that the next events are a new stream's, from its opening on: the
    /// provider's stream ended, for `reason`, and its owner subscribes again. Readers are told at once, once however
    /// often it comes before observing resumes, that nothing is known since the last moment observed
    /// (`SessionEvent.notObserving`); when the engine has read the new opening they are given the gap from that moment,
    /// and what changed. A resync of the provider under way is given up: that gap covers the provider's gaps held with
    /// it.
    mutating func beginOpening(after reason: GapReason) {
        if reopening == nil {
            if !isInRun {
                engine.settle()
                publishStep(everythingResolved: true)
            }
            // Inside a resync of the provider, the table is at the end of its gap already.
            let since = publisher.latest ?? heldGaps.first?.from ?? engine.table.latest
            reopening = (reason, since)
            if let since {
                publish(publisher.stopObserving(since: since))
            }
        }
        heldGaps = []
        resubscriptions += 1
        engine.beginOpening(after: reason)
        publisher.noteFirstPass(isOver: engine.isFirstPassOver)
    }

    /// A gap outside a run: what the moment before it settled is published first, at that moment. A gap that starts a
    /// resync is held with the resync; any other is passed on, then what it changed.
    private mutating func take(_ gap: ObservationGap) {
        engine.settle()
        publishStep(everythingResolved: true)
        engine.apply(.gap(gap))
        if engine.isInRun {
            heldGaps.append(gap)
            return
        }
        publish(publisher.pass(gap))
        publishStep(everythingResolved: true)
    }

    /// Publishes a run once the engine says it has ended: a second opening's gap and what changed, the provider's
    /// resync, or what the opening found.
    private mutating func finishRunIfOver() {
        guard !engine.isInRun else { return }
        if reopening != nil {
            finishReopening()
        } else if !heldGaps.isEmpty {
            publishResync()
        } else {
            publishStep(everythingResolved: true)
        }
    }

    /// The engine has read the new opening: observing resumed at its latest moment. The readers are given the gap from
    /// the last moment observed, then what changed.
    private mutating func finishReopening() {
        guard let started = reopening else { return }
        reopening = nil
        var resumed: ObservationGap?
        if let from = started.from, let to = engine.table.latest {
            resumed = ObservationGap(from: min(from, to), to: to, reason: started.reason)
        }
        takeStock(everythingResolved: true)
        publish(publisher.step(engine.sessions, at: engine.table.latest, after: resumed))
    }

    /// Before what changed is published: which processes to watch now, and whether the first pass over the signatures
    /// is over with the sessions about to be told.
    private mutating func takeStock(everythingResolved: Bool) {
        let answeredAgain = engine.takeAnsweredAgain()
        focus.update(from: engine, answeredAgain: answeredAgain, everythingResolved: everythingResolved)
        publisher.noteFirstPass(isOver: engine.isFirstPassOver)
    }

    private mutating func publishStep(everythingResolved: Bool) {
        takeStock(everythingResolved: everythingResolved)
        publish(publisher.step(engine.sessions, at: engine.table.latest))
    }

    /// The provider's resync ended: its gaps, then a resync of the sessions.
    ///
    /// A gap that starts a resync starts at the last moment the reader was given. The provider's starts at the last
    /// moment it gave the seam, which may be later, when nothing the seam publishes changed meanwhile; so the first of
    /// them reaches the readers from the last moment published, which covers the provider's span and claims nothing
    /// false. Gaps of another reason inside the resync, which the provider's contract rules out, are covered by one
    /// gap that starts a resync.
    private mutating func publishResync() {
        takeStock(everythingResolved: true)
        var gaps = heldGaps
        heldGaps = []
        if let first = gaps.first, let last = gaps.last {
            let from = min(publisher.latest ?? first.from, first.from)
            if !gaps.allSatisfy(\.reason.startsResync) {
                gaps = ObservationGap(from: from, to: max(from, last.to), reason: .subscriberFellBehind)
                    .map { [$0] } ?? []
            } else if let widened = ObservationGap(from: from, to: first.to, reason: first.reason) {
                gaps[0] = widened
            }
        }
        publish(publisher.resync(engine.sessions, after: gaps))
    }

    private mutating func publish(_ events: [SessionEvent]) {
        guard !events.isEmpty else { return }
        for id in Array(readers.keys) {
            let before = readers[id]?.timesFellBehind ?? 0
            readers[id]?.append(events)
            if (readers[id]?.timesFellBehind ?? 0) > before {
                readersFellBehind += 1
            }
        }
    }
}

// MARK: - Readers

extension SessionSeam {
    /// Adds a reader, with its opening: every session published, as it stands. A test may give it a smaller buffer.
    mutating func subscribe(_ id: UInt64, limit: Int? = nil) {
        readers[id] = SessionReaderBuffer(
            opening: publisher.opening(),
            start: publisher.latest,
            limit: limit ?? bufferLimit
        )
    }

    /// Lets a reader go.
    mutating func unsubscribe(_ id: UInt64) {
        readers[id] = nil
    }

    /// Whether this reader is known.
    func isSubscribed(_ id: UInt64) -> Bool {
        readers[id] != nil
    }

    /// Whether this reader has an event to take now.
    func hasEvent(for id: UInt64) -> Bool {
        readers[id]?.hasNext ?? false
    }

    /// The next event for a reader, or `nil` when there is none yet.
    mutating func next(for id: UInt64) -> SessionEvent? {
        let publisher = publisher
        return readers[id]?.next { held, from in publisher.resync(for: held, from: from) }
    }

    /// How many readers there are.
    var readerCount: Int {
        readers.count
    }

    /// The buffer of one reader, for tests and measurements.
    func buffer(of id: UInt64) -> SessionReaderBuffer? {
        readers[id]
    }
}

// MARK: - What a reader may ask

extension SessionSeam {
    /// Every session published, with the latest moment and the counts.
    func snapshot() -> SessionSnapshot {
        var counts = SessionCounts()
        counts.endedSessionsDropped = engine.endedSessionsDropped
        counts.memoryEvictions = engine.memory.evictions
        counts.exitsDroppedAtLimit = engine.table.exitsDroppedAtLimit
        counts.eventsAfterSettle = engine.eventsAfterSettle
        counts.resubscriptions = resubscriptions
        counts.endsNotReported = publisher.endsNotReported
        counts.readersFellBehind = readersFellBehind
        return SessionSnapshot(
            sessions: publisher.sessions,
            changeCount: publisher.changeCount,
            latest: publisher.latest,
            observedThrough: publisher.observedThrough,
            notObservedSince: publisher.notObservedSince,
            firstPassEnded: publisher.isFirstPassOver,
            counts: counts
        )
    }

    /// The resolver's latest answer for a process, or why there is none. An answer is given only once it is worked out
    /// for what the stream last said of the process: while the engine holds news of it not yet resolved, or a run
    /// (the opening, a resync, a second opening) is under way, which may change any answer, or the process is
    /// reported only in a second opening the engine holds, it is not yet resolved.
    func attribution(of process: ProcessKey) -> SessionAttribution {
        let known = engine.table.process(process) != nil
        if isInRun, known || engine.heldOpening.contains(where: { Self.reports($0, process) }) {
            return .notYetResolved
        }
        if engine.hasNews(bearingOn: process) {
            return .notYetResolved
        }
        if let answer = engine.answer(for: process) {
            return .answered(answer)
        }
        return known ? .notYetResolved : .notYetSeen
    }

    /// The latest records of a process and of those above it, as the engine's table holds them
    /// (`ProcessTable.records(along:)`). Whether the process has an answer is `attribution(of:)`'s to say.
    func records(along process: ProcessKey) -> [ObservedProcess] {
        engine.table.records(along: process)
    }

    /// Whether a process event reports this process.
    private static func reports(_ event: ProcessEvent, _ process: ProcessKey) -> Bool {
        switch event {
        case let .appeared(record), let .changed(record), let .exited(record): record.key == process
        case .gap, .resynchronized, .firstPassEnded: false
        }
    }
}
