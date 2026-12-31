// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet

/// One thing the store is asked to do. One is under way at a time.
enum FlowStep: Sendable {
    /// Names the browsers in use, and clears what is stored of where they connected.
    case scrub(BrowserList)
    /// Reads what the last run of Sight left with no end.
    case readLeftovers
    /// Records a provider's run.
    case openRun(ConnectionProviderID, FlowRun)
    /// Writes a batch.
    case write(FlowBatch)
}

/// What came of a step.
enum FlowStepResult: Sendable {
    case done
    case leftovers(FlowLeftovers)
    case opened(FlowRunID)
    case failed(FlowSinkError)
    case held
}

/// What the store is asked, and when.
extension FlowCore {
    // MARK: - Steps

    /// The store's next step, if there is one to take now. The caller takes it and says what came of it with `finish`.
    /// The order is what keeps the promises: no batch is written before the store knows the browsers, and none of a run
    /// before what the last run of Sight left is known.
    mutating func nextStep(at _: FlowMoment) -> FlowStep? {
        guard hasStep else { return nil }
        let step = chooseStep()
        isStepUnderWay = step != nil
        return step
    }

    /// Whether there may be a step to take now.
    var hasStep: Bool {
        guard !isStepUnderWay, retryAt == nil else { return false }
        return owesScrub || leftovers == nil || (!isBatchHeld && (queue.isBatchFull || isCommitDue))
            || (!isQuitting && lanes.values.contains { $0.phase == .awaitingRun })
    }

    private mutating func chooseStep() -> FlowStep? {
        if owesScrub {
            owesScrub = false
            return .scrub(browsers)
        }
        if leftovers == nil {
            return .readLeftovers
        }
        for source in sources where !isQuitting {
            if let lane = lanes[source], lane.phase == .awaitingRun, let run = lane.opening {
                return .openRun(source, run)
            }
        }
        return queue.isBatchFull || isCommitDue ? batch().map { .write($0) } : nil
    }

    /// Takes in what came of the step under way.
    mutating func finish(_ step: FlowStep, _ result: FlowStepResult, at moment: FlowMoment) {
        isStepUnderWay = false
        switch (step, result) {
        case let (.scrub(list), .done):
            scrubsFailed = 0
            cleared(list)
        case let (.readLeftovers, .leftovers(found)):
            take(found, at: moment)
        case let (.openRun(source, run), .opened(id)):
            opened(source, FlowLane.Run(id: id, run: run))
        case let (.openRun(source, _), .failed(.refused)):
            // Nothing of a run the store cannot hold can be written.
            lanes[source]?.phase = .givenUp
        case let (.write(batch), .done):
            wrote(batch, at: moment)
        case (.write, .held):
            queue.finishFailed()
            takeBackWhatWaits()
            isBatchHeld = true
        case let (.write(batch), .failed(.refused)):
            refused(batch)
            takeBackWhatWaits()
        case let (_, .failed(error)):
            fail(step, error, at: moment)
        default:
            break
        }
        letGoOfEnded(at: moment)
        applyEffects(at: moment)
        if isQuitting, !queue.items.isEmpty || !effects.isEmpty {
            isCommitDue = true
        }
    }

    /// What was being written waits again, and no step is taken for a while. An answer may have come meanwhile that a
    /// program is a browser's.
    private mutating func fail(_ step: FlowStep, _ error: FlowSinkError, at moment: FlowMoment) {
        queue.finishFailed()
        takeBackWhatWaits()
        counts.writesFailed += 1
        if case let .scrub(list) = step {
            // A list named meanwhile gets its own try at once, even if it names the same browsers.
            scrubsFailed = !owesScrub && list == browsers ? scrubsFailed + 1 : 0
            owesScrub = true
            retryAt = moment.elapsed + limits.scrubWait(after: scrubsFailed)
        } else {
            owesScrub = owesScrub || error == .browsersNotNamed
            retryAt = moment.elapsed + limits.commitEvery
        }
    }

    /// Takes in what the last run of Sight left. A provider that is no longer read has no opening to end its runs, so
    /// they end now.
    private mutating func take(_ found: FlowLeftovers, at moment: FlowMoment) {
        leftovers = found
        let left = Set(found.runs.map(\.run.source)).sorted { $0.rawValue < $1.rawValue }
        for source in left where lanes[source] == nil {
            endLeftovers(of: source, at: moment.store)
        }
        let read = found.runs.filter { $0.run.source == sessions.source }.map(\.progress.readThrough).max()
        sessions.take(left: found.sessions, lastSeen: read)
    }

    // MARK: - Batches

    /// Whether there is anything to say to the store: what waits, or, once a minute, how far each run was read.
    func hasNews(at moment: FlowMoment) -> Bool {
        guard queue.items.isEmpty else { return true }
        return committedMinute != Self.minute(of: moment.store) && lanes.values.contains { $0.run != nil }
    }

    /// The next batch: the first items of the queue and, when they are all of it, each run's minutes of coverage and
    /// how far it was read. `nil` when there is nothing to write.
    private mutating func batch() -> FlowBatch? {
        let items = queue.take()
        isCommitAsked = false
        isBatchWhole = items.count == queue.items.count && (items.isEmpty || !isSeekingRefused)
        let batch = FlowBatch(items, coverage: isBatchWhole ? coverage : [], runs: isBatchWhole ? progress : [])
        guard batch.isEmpty else { return batch }
        isCommitDue = false
        return nil
    }

    /// Each run's minutes of coverage that are not written yet.
    private var coverage: [CoverageReading] {
        sources.flatMap { source in
            (lanes[source]?.coverage ?? [:]).values.sorted { $0.minute < $1.minute }
        }
    }

    /// How far each run was read, as far as the store has all of it once this batch is written: never past a
    /// connection that is still held.
    private var progress: [FlowRunProgress] {
        sources.compactMap { source in
            guard let lane = lanes[source], let run = lane.run, let reached = lane.reached else { return nil }
            let read = min(reached, waiting.readBefore(source) ?? reached)
            return try? FlowRunProgress(
                run: run.id,
                of: run.run,
                readThrough: max(read, run.run.started),
                latestLook: run.run.hasLooks ? lane.latestLook : nil,
                ended: nil
            )
        }
    }

    private mutating func wrote(_ batch: FlowBatch, at moment: FlowMoment) {
        queue.finishWritten()
        for source in sources {
            if let progress = batch.runs.first(where: { $0.run == lanes[source]?.run?.id }) {
                lanes[source]?.committed = progress.readThrough
            }
        }
        for reading in batch.coverage {
            forget(reading)
        }
        guard isBatchWhole else { return }
        // What came while it was written waits for the next commit, but for what takes a far end back.
        isCommitDue = queue.takesBackFarEnd || isCommitAsked
        isSeekingRefused = false
        committedMinute = Self.minute(of: moment.store)
    }

    /// The store refused a batch, and would again. Its items are first tried without what is said about the runs, then
    /// by halves, until what is refused is alone; that is left out.
    private mutating func refused(_ batch: FlowBatch) {
        isCommitDue = true
        if queue.inFlight == 0 {
            counts.changesRefused += 1
            batch.coverage.forEach { forget($0) }
            isSeekingRefused = false
            isCommitDue = queue.takesBackFarEnd || isCommitAsked
        } else if isBatchWhole, !batch.coverage.isEmpty || !batch.runs.isEmpty {
            isSeekingRefused = true
            queue.finishFailed()
        } else if let item = queue.finishRefused() {
            isSeekingRefused = false
            leaveOut(item)
        } else {
            isSeekingRefused = true
        }
    }

    /// Leaves out an item the store refused. Without its first record the store has nothing of a connection, so its
    /// later ones go too, and so does what is remembered of it.
    private mutating func leaveOut(_ item: FlowItem) {
        counts.changesRefused += 1
        guard case let .change(.opened(opening), _) = item else { return }
        let connection = opening.facts.connection
        queue.removeChanges(of: connection)
        open.close(connection)
        ended.remove { $0.connection == connection }
        tail.forget(connection)
    }

    // MARK: - Coverage

    /// The providers to ask for their counts now: at every commit, and as soon as a run begins.
    mutating func takePoll() -> [ConnectionProviderID] {
        guard isPollDue else { return [] }
        isPollDue = false
        return sources.filter { lanes[$0]?.run != nil && lanes[$0]?.phase != .notSubscribed }
    }

    /// Takes in what a provider says of itself, for the minute it is.
    mutating func take(
        _ capabilities: ProviderCapabilities,
        _ status: FlowSourceStatus,
        from source: ConnectionProviderID,
        at moment: FlowMoment
    ) {
        guard let run = lanes[source]?.run else { return }
        let minute = Self.minute(of: moment.store)
        let earlier = lanes[source]?.coverage[minute]
        guard let reading = try? CoverageReading(
            run: run.id,
            minute: minute,
            interval: [capabilities.interval, earlier?.interval].compactMap(\.self).max(),
            state: status.state,
            unreadable: Self.count(capabilities.unreadableProcesses, earlier?.unreadable),
            overLimit: Self.count(capabilities.connectionsOverLimit, earlier?.overLimit),
            processesOverLimit: status.processesOverLimit
        ) else { return counts.recordsRefused += 1 }
        lanes[source]?.coverage[minute] = reading
        if let count = lanes[source]?.coverage.count, count > limits.coverageMinutes,
           let oldest = lanes[source]?.coverage.keys.min()
        {
            lanes[source]?.coverage[oldest] = nil
        }
        if let gap = try? sessions.growingGap(now: moment.store), room >= 1 {
            queue.append(.gap(gap))
        }
        take(status.watchLimited, as: .watchLimited, from: source)
        take(status.lookLimited, as: .lookLimited, from: source)
    }

    /// Hands over the time in which a provider was at one of its two limits, as a gap of the process stream with the
    /// reason that says which: again each time it has grown, which takes the place of what is stored under the same
    /// start, and with nothing from before the person erased. Where there is no room for it, the next answer has it
    /// still.
    private mutating func take(_ span: ObservationGap?, as reason: GapReason, from source: ConnectionProviderID) {
        guard room >= 1, let span = span.flatMap({ lanes[source]?.storeTime($0) }),
              let gap = ObservationGap(
                  from: max(span.from, sessions.floor ?? span.from), to: span.to, reason: reason
              ),
              lanes[source]?.limited[reason] != gap,
              let stored = try? FlowGap(source: source, stream: .processes, gap: gap)
        else { return }
        lanes[source]?.limited[reason] = gap
        queue.append(.gap(stored))
    }

    /// Forgets a minute the store has, unless it was read again since.
    private mutating func forget(_ reading: CoverageReading) {
        for (source, lane) in lanes where lane.run?.id == reading.run && lane.coverage[reading.minute] == reading {
            lanes[source]?.coverage[reading.minute] = nil
        }
    }

    private static func count(
        _ latest: Observed<UInt32>,
        _ earlier: CountReading?
    ) throws(FlowValueRefusal) -> CountReading {
        let latest = FlowFact(latest)
        let highest = [latest.value, earlier?.maximum].compactMap(\.self).max()
        return try CountReading(latest: latest, maximum: highest)
    }

    /// The start of a time's minute, in Unix seconds.
    static func minute(of time: Date) -> Int64 {
        Int64((time.timeIntervalSince1970 / 60).rounded(.down)) * 60
    }
}

extension FlowBatch {
    /// A batch of queued items, in their order. Of one session the last word stands: whether it is kept or not.
    init(_ items: ArraySlice<FlowItem>, coverage: [CoverageReading], runs: [FlowRunProgress]) {
        var sessions: [FlowSession] = []
        var notKept: [SessionRoot] = []
        var changes: [FlowChange] = []
        var signatures: [FlowSignature] = []
        var exits: [FlowProcessExit] = []
        var gaps: [FlowGap] = []
        var ended: [FlowRunProgress] = []
        for item in items {
            switch item {
            case let .change(change, _): changes.append(change)
            case let .signature(signature): signatures.append(signature)
            case let .exit(exit): exits.append(exit)
            case let .gap(gap): gaps.append(gap)
            case let .session(session):
                notKept.removeAll { $0 == session.root }
                sessions.append(session)
            case let .sessionNotKept(root):
                sessions.removeAll { $0.root == root }
                notKept.append(root)
            case let .runEnded(run): ended.append(run)
            }
        }
        self.init(
            runs: ended + runs,
            sessions: sessions,
            sessionsNotKept: notKept,
            changes: changes,
            signatures: signatures,
            exits: exits,
            gaps: gaps,
            coverage: coverage
        )
    }
}
