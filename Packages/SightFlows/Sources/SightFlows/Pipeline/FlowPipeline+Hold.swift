// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

extension FlowPipeline {
    /// Changes the browsers and the agents, as when the registry is refreshed, the person adds a browser or another app
    /// becomes their default one. What was stored of where a new browser connected is cleared, and nothing more is
    /// written until it is.
    ///
    /// `recognizing` is to change what recognizes the agents. A program may leave one list for the other, and until it
    /// is recognized by the new registry it must not be taken for neither. So while `recognizing` runs, the old list
    /// and the new one are in use together. It may do nothing when the registry stays.
    ///
    /// Changes are made one at a time, in the order in which they were asked for, and to their end though the caller is
    /// cancelled. So `recognizing` must not ask for another: that one would wait for it. A superseded hold is skipped.
    public func change(
        to browsers: BrowserList,
        agents: FlowAgents,
        during hold: FlowHold? = nil,
        recognizing: @escaping @Sendable () async -> Void
    ) async {
        let before = latestChange
        let turn = Task {
            await before?.value
            guard hold == nil || sink.hold === hold else { return }
            clearance = nil
            pending = nil
            core.use(core.browsers.union(browsers))
            pump()
            // Before the sessions: one of a new agent is then stored with its name.
            core.use(agents)
            await recognizing()
            guard hold == nil || sink.hold === hold else { return }
            pending = hold
            core.use(browsers, again: hold != nil)
            pump()
        }
        latestChange = turn
        await turn.value
    }

    /// After installing the new names, ask whether this change cleared both the file and the queue. Only then
    /// may the store reopen. A flush, even one that finished, says nothing about it.
    public func goOnWriting(after change: FlowHold) -> Bool {
        guard isRunning, let clearance, clearance.hold === change, sink.resume(clearance) else { return false }
        self.clearance = nil
        pending = nil
        core.isBatchHeld = false
        _ = commitNow()
        return true
    }

    /// An unrelated success, such as clearing while a batch waits, cannot end a run of write failures.
    func note(_ step: FlowStep, _ result: FlowStepResult) {
        switch result {
        case .failed(.writeFailed), .failed(.notOpen):
            if case .scrub = step, sink.hold != nil {
                return
            }
            consecutiveFailures += 1
        case .done:
            if case .write = step, consecutiveFailures != 0 {
                consecutiveFailures = 0
                recoveries += 1
            }
        default:
            break
        }
    }

    /// During a hold even a revision may still be waiting to teach a row the signature.
    func saveSignatures() async {
        let signatures = core.queue.items.compactMap { item -> FlowSignature? in
            if case let .signature(signature) = item {
                return signature
            }
            guard case let .change(.revised(revision), _) = item,
                  let process = revision.attribution.process, process.signing.isKnown else { return nil }
            return FlowSignature(process: process, connection: revision.connection)
        }
        guard !signatures.isEmpty else { return }
        do {
            try await sink.writeSignaturesAtStop(signatures)
        } catch {
            consecutiveFailures += 1
        }
    }

    func saveLosses(_ losses: [FlowGap]) async {
        do {
            try await sink.writeLosses(losses)
        } catch {
            consecutiveFailures += 1
        }
    }
}

extension FlowCore {
    /// The reader has already seen the loss, even if there is no room yet for the restatement that follows.
    func loss(_ gap: ObservationGap, from source: ConnectionProviderID, stream: FlowStream) -> FlowGap? {
        guard gap.reason == .subscriberFellBehind else { return nil }
        let offset = stream == .connections ? lanes[source]?.offset : sessions.offset
        guard let offset else { return nil }
        let earlier = stream == .connections ? lanes[source]?.restated.gap : nil
        // An opening already covers the whole time since the stream ended. Only a resync has its own gap.
        if stream == .connections, lanes[source]?.phase == .restating, earlier == nil {
            return nil
        }
        guard let stored = ObservationGap(
            from: (earlier ?? gap).from.addingTimeInterval(offset),
            to: max((earlier ?? gap).to, gap.to).addingTimeInterval(offset), reason: gap.reason
        ) else { return nil }
        return try? FlowGap(source: source, stream: stream, gap: stored)
    }

    func discarded(at cutoff: FlowMoment) -> [FlowGap] {
        sources.flatMap { source -> [FlowGap] in
            guard let lane = lanes[source], let run = lane.run else { return [] }
            let start = lane.committed ?? run.run.started
            guard start < cutoff.store,
                  let span = ObservationGap(from: start, to: cutoff.store, reason: .fellBehind) else { return [] }
            let streams: [FlowStream] = source == sessions.source ? [.connections, .processes] : [.connections]
            return streams.compactMap { try? FlowGap(source: source, stream: $0, gap: span) }
        }
    }
}
