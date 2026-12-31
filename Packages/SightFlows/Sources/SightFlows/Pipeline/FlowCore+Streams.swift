// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsSessions
import SightCore
import SightNet

/// The providers' streams, and the session feed's.
extension FlowCore {
    // MARK: - A provider's stream

    /// A provider was subscribed to: its opening is under way.
    mutating func subscribed(
        to source: ConnectionProviderID,
        _ capabilities: ProviderCapabilities,
        streamTime: Date,
        at moment: FlowMoment
    ) {
        guard lanes[source]?.phase == .notSubscribed else { return }
        lanes[source]?.phase = .restating
        lanes[source]?.restated = FlowRestated()
        lanes[source]?.capabilities = capabilities
        lanes[source]?.subscribed = moment.store
        if lanes[source]?.run == nil {
            // Both clocks count alike from here on, so one difference serves the run however often it is read again.
            lanes[source]?.offset = moment.store.timeIntervalSince(streamTime)
        }
    }

    /// A provider's stream ended. What was open stays open until its next opening says what became of it.
    mutating func streamEnded(_ source: ConnectionProviderID) {
        guard lanes[source]?.phase != .givenUp else { return }
        lanes[source]?.phase = .notSubscribed
        lanes[source]?.restated = FlowRestated()
    }

    /// Takes in one event of a provider's stream.
    mutating func take(_ event: ConnectionEvent, from source: ConnectionProviderID, at moment: FlowMoment) {
        switch lanes[source]?.phase {
        case .restating:
            restate(event, from: source)
        case .live:
            apply(event, from: source, at: moment)
        case .notSubscribed, .awaitingRun, .givenUp, nil:
            counts.recordsRefused += 1
        }
    }

    /// Collects an opening or a resync, to be applied whole at its marker.
    private mutating func restate(_ event: ConnectionEvent, from source: ConnectionProviderID) {
        switch event {
        case let .appeared(record), let .ended(record):
            if lanes[source]?.restated.take(record) != true {
                counts.recordsRefused += 1
            }
        case let .lookedAt(time):
            lanes[source]?.restated.looked = time
        case let .gap(gap) where gap.reason == .subscriberFellBehind:
            lanes[source]?.restated.startOver(gap)
        case .resynchronized:
            finishRestating(source)
        case .updated, .gap:
            counts.recordsRefused += 1
        }
    }

    private mutating func apply(_ event: ConnectionEvent, from source: ConnectionProviderID, at moment: FlowMoment) {
        guard let lane = lanes[source] else { return }
        switch event {
        case let .appeared(record):
            take(record, from: source, mayBegin: true, at: moment)
            moveReached(source, past: record)
        case let .updated(record), let .ended(record):
            take(record, from: source, mayBegin: false, at: moment)
            moveReached(source, past: record)
        case let .lookedAt(time):
            lanes[source]?.latestLook = lane.storeTime(time)
            moveReached(source, to: lane.storeTime(time))
        case let .gap(gap) where gap.reason == .subscriberFellBehind:
            lanes[source]?.phase = .restating
            lanes[source]?.restated = FlowRestated(gap: gap)
        case let .gap(gap):
            guard let gap = lane.storeTime(gap),
                  let stored = try? FlowGap(source: source, stream: .connections, gap: gap)
            else { return counts.recordsRefused += 1 }
            queue.append(.gap(stored))
            if lane.run?.run.hasLooks == false {
                moveReached(source, to: gap.to)
            }
        case .resynchronized:
            counts.recordsRefused += 1
        }
    }

    /// A provider with exact times is read as far as its latest event. One that looks is read as far as its latest
    /// look, which it says itself.
    private mutating func moveReached(_ source: ConnectionProviderID, past record: ObservedConnection) {
        guard let lane = lanes[source], lane.run?.run.hasLooks == false else { return }
        moveReached(source, to: lane.storeTime(record.end?.time ?? record.lastSeen))
    }

    private mutating func moveReached(_ source: ConnectionProviderID, to time: Date) {
        let reached = lanes[source]?.reached ?? time
        lanes[source]?.reached = max(reached, time)
    }

    // MARK: - The marker

    /// The marker of an opening or a resync. The first opening of a run waits for the store to know the run; any other
    /// is applied against what was open before it.
    private mutating func finishRestating(_ source: ConnectionProviderID) {
        guard let lane = lanes[source] else { return }
        let looked = lane.restated.looked.map(lane.storeTime)
        guard let run = lane.run else {
            guard let opening = lane.capabilities.flatMap({ capabilities in
                try? FlowRun(
                    capabilities: capabilities,
                    started: min(lane.subscribed, looked ?? lane.subscribed),
                    streamOffset: lane.offset,
                    offsetSettled: false
                )
            }) else {
                lanes[source]?.phase = .givenUp
                return
            }
            lanes[source]?.opening = opening
            lanes[source]?.phase = .awaitingRun
            return
        }
        lanes[source]?.phase = .live
        // A resync comes with its gap. An opening of a run under way, after its stream had ended, comes with none: what
        // happened since the stream was last read was not seen.
        let reached = lane.reached ?? run.run.started
        let gap = if let resync = lane.restated.gap {
            lane.storeTime(resync)
        } else {
            ObservationGap(from: reached, to: max(reached, looked ?? lane.subscribed), reason: .notRunning)
        }
        if let gap {
            leaveOut(source, gap: gap, run: run, looked: lane.latestLook)
        }
        applyRestated(source, reached: max(reached, looked ?? gap?.to ?? reached), look: looked)
    }

    /// The store knows a provider's run: its opening is applied, after what the last run of Sight left is ended.
    ///
    /// The provider's stream may have ended meanwhile. The run then has seen nothing yet, and the next opening of the
    /// stream is applied to it like any after a stream that ended.
    mutating func opened(_ source: ConnectionProviderID, _ run: FlowLane.Run) {
        guard lanes[source] != nil, lanes[source]?.run == nil else { return }
        lanes[source]?.run = run
        lanes[source]?.offset = run.run.streamOffset
        lanes[source]?.opening = nil
        isPollDue = true
        guard let lane = lanes[source] else { return }
        let isWhole = lane.phase == .awaitingRun
        let looked = isWhole ? lane.restated.looked.map(lane.storeTime) : nil
        let start = max(run.run.started, looked ?? run.run.started)
        endLeftovers(of: source, at: start)
        if isWhole {
            lanes[source]?.phase = .live
            applyRestated(source, reached: start, look: looked)
        } else {
            effects.append(.reached(source, start, look: nil))
        }
    }

    /// Ends what the last run of Sight left of a provider, at a moment of this one. An ordinary start, which looks
    /// soon, is no gap of its own.
    mutating func endLeftovers(of source: ConnectionProviderID, at start: Date) {
        guard let leftovers else { return }
        let isOrdinary = start.timeIntervalSince(appStarted) <= limits.ordinaryStart / .seconds(1)
        effects += leftovers.ending(
            source,
            at: start,
            appStarted: isOrdinary ? start : appStarted,
            processes: sessions.source == source
        )
    }

    /// Ends inside the gap what was open before an opening or a resync that it left out.
    private mutating func leaveOut(
        _ source: ConnectionProviderID,
        gap: ObservationGap,
        run: FlowLane.Run,
        looked: Date?
    ) {
        let restated = lanes[source]?.restated ?? FlowRestated()
        let missing = connections(of: source).filter { !restated.contains($0) }.sorted { $0.rawValue < $1.rawValue }
        if gap.from < gap.to || !missing.isEmpty,
           let stored = try? FlowGap(source: source, stream: .connections, gap: gap)
        {
            effects.append(.item(.gap(stored)))
        }
        for connection in missing {
            // The last look a connection was seen at is the store's to set, where its row says the looks still saw it.
            guard let end = try? FlowEndInsideGap(
                connection: connection,
                gap: gap,
                bytes: run.run.bytesReasonInsideGap,
                lastSeen: looked.map { min($0, gap.from) }
            ) else { continue }
            effects.append(.endInsideGap(connection, end))
        }
        lanes[source]?.erased.formIntersection(restated.records.map(\.id))
    }

    /// Every connection of a provider that was open when its stream was last read: those handed over, those that are
    /// held, and those of an opening that was not applied to its end.
    private func connections(of source: ConnectionProviderID) -> [ConnectionID] {
        let pending = effects[nextEffect...].compactMap { effect -> ConnectionID? in
            guard case let .record(record, from) = effect, from == source, record.end == nil else { return nil }
            return open[record.id] == nil && waiting[record.id] == nil ? record.id : nil
        }
        return open.connections(of: source) + waiting.connections(of: source) + pending
    }

    private mutating func applyRestated(_ source: ConnectionProviderID, reached: Date, look: Date?) {
        effects += (lanes[source]?.restated.records ?? []).map { .record($0, source) }
        effects.append(.reached(source, reached, look: look))
        lanes[source]?.restated = FlowRestated()
    }

    // MARK: - The session feed

    /// The session feed was subscribed to.
    mutating func subscribedToSessions(streamTime: Date, at moment: FlowMoment) {
        sessions.begin(offset: moment.store.timeIntervalSince(streamTime))
    }

    /// Takes in one event of the session feed.
    mutating func take(_ event: SessionEvent, at moment: FlowMoment) {
        do throws(FlowValueRefusal) {
            for item in try sessions.take(event, agents: joiner.agents, now: moment.store) {
                queue.append(item)
            }
        } catch {
            counts.recordsRefused += 1
        }
    }
}

extension FlowLeftovers {
    /// What ends the runs a provider left, and what was open in them: between the last moment each was read and the
    /// first moment of the new run. The process stream of the same provider was not read either.
    ///
    /// Two gaps tell of that time: Sight was not running until it started, and from then on it was not looking yet, as
    /// while the store's files are rebuilt. The first of them is all there is where it started with the new run, and
    /// the second where the same start of Sight read until then.
    func ending(
        _ source: ConnectionProviderID,
        at start: Date,
        appStarted: Date,
        processes: Bool
    ) -> [FlowCore.Effect] {
        let left = runs.filter { $0.run.source == source }
        guard let read = left.map(\.progress.readThrough).max() else { return [] }
        let started = max(read, min(appStarted, start))
        // Store time may have moved back since the last run. A gap of no length then says that something was missed,
        // and it is told of only where no other one says so.
        let asleep = left.map(\.progress.readThrough).filter { $0 < started || start <= started }
        // Repeated stops can leave several runs of one provider open. Their restart spans have the same end.
        var gaps = asleep.min().map { [ObservationGap(from: $0, to: started, reason: .notRunning)] } ?? []
        if started < start {
            gaps.append(ObservationGap(from: started, to: start, reason: .notLooking))
        }
        let streams: [FlowStream] = processes ? [.connections, .processes] : [.connections]
        let items = gaps.compactMap(\.self).flatMap { gap in
            streams.compactMap { try? FlowGap(source: source, stream: $0, gap: gap) }
        }
        let remaining = items.flatMap { $0.subtracting(losses) }
        return remaining.map { .item(.gap($0)) } + left.flatMap { ending($0, at: start) }
    }

    /// What was open in a run ended at some moment of the whole time, whichever the gap.
    private func ending(_ left: FlowRunRecord, at start: Date) -> [FlowCore.Effect] {
        let read = left.progress.readThrough
        guard let gap = ObservationGap(from: read, to: max(read, start), reason: .notRunning) else { return [] }
        let items = connections.filter { $0.run == left.id }.compactMap { connection in
            let end = try? FlowEndInsideGap(
                connection: connection.id,
                gap: gap,
                bytes: left.run.bytesReasonInsideGap,
                lastSeen: left.progress.latestLook.map { min($0, read) }
            )
            return end.map { FlowItem.change(.endedInsideGap($0), owner: nil) }
        }
        let progress = try? FlowRunProgress(
            run: left.id,
            of: left.run,
            readThrough: read,
            latestLook: left.progress.latestLook,
            ended: read
        )
        return (items + [progress.map { .runEnded($0) }].compactMap(\.self)).map { .item($0) }
    }
}
