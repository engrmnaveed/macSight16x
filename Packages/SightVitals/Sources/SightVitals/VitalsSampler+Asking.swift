// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Asking the sources what they can tell: when a run starts, and again whenever the answer may have changed
/// (docs/engineering/architecture.md §6.2).
///
/// Every request is made by the run, in a task of its own, and is counted in `capabilityAsks`: whatever asks for it,
/// at most one request to a source is under way and one more remembered, and a source is asked at most once in any
/// whole second of the run. A request that times out leaves the last table in place.
extension VitalsSampler {
    // MARK: - While a run lasts

    /// Opens a run's line for the sources' requests, and notes every source to be asked.
    func beginAsking() -> SourceRequestLine {
        let line = SourceRequestLine()
        requestLine = line
        requestCheck = nil
        requestsTakenIn = nil
        connected = []
        timedOutAsks = []
        capabilityAsks = CapabilityAsks()
        factAsks = CapabilityAsks()
        factsReadFailed = []
        beginResting()
        askEverySource()
        return line
    }

    /// Stops asking, as soon as the run is cancelled: whatever a source still asks through the run's line does
    /// nothing, an answer still to come is not applied, and every caller waiting for an answer returns.
    func stopAsking() {
        requestLine?.close()
        requestLine = nil
        requestCheck = nil
        let waiting = answerWaiters.values.map(\.continuation)
        answerWaiters = [:]
        for continuation in waiting {
            continuation.resume()
        }
    }

    /// Notes every source to be asked again at the run loop's next pass, or, for one that rests, once it is watched.
    func askEverySource() {
        for id in order {
            capabilityAsks.want(id)
        }
    }

    /// Starts a request to each source that is waiting to be asked and may be asked now, each in its own task of the
    /// run, so a source that never answers holds only itself. A source's first request of a run is preceded by
    /// `connect(_:)`.
    func startAsks(at now: Duration) {
        capabilityAsks.recheck(at: now)
        guard let requestLine else { return }
        for id in capabilityAsks.start(at: now) {
            guard let source = sources[id] else {
                capabilityAsks.finished(id)
                continue
            }
            let ask = nextAsk()
            let isFirst = connected.insert(id).inserted
            // A source used only while watched can be asked for the first time long after the start.
            let isFromStart = isFirst && (now < .seconds(1) || !usedOnlyWhileWatched.contains(id))
            let requests = SourceRequests(of: id, on: requestLine)
            let task = Task {
                defer {
                    pending[.ask(id)] = nil
                    capabilityAsks.finished(id)
                    resumeAnswered()
                    wakeIfSooner()
                }
                if isFirst {
                    await source.connect(requests)
                }
                guard !Task.isCancelled else { return }
                let capabilities = await source.capabilities()
                // The opening answer counts from the run's start. Later answers take effect on arrival.
                guard returnedInTime(.ask(id)), !Task.isCancelled, self.requestLine === requestLine,
                      apply(capabilities, to: id, ask: ask, at: isFromStart ? .zero : elapsed())
                else {
                    await source.discardAnswer()
                    // A fan read needs the count this refresh just lost. Allow one prompt retry per minute.
                    if source is FanSource, sourceCapabilities[id]?.isAvailable == true {
                        capabilityAsks.wantAfterDrop(id, at: observed)
                    }
                    return
                }
                if capabilities.isAvailable {
                    factAsks.want(id)
                }
            }
            track(.ask(id), task: task)
        }
    }

    /// Takes a source's capabilities, and reads it or stops reading it to match. The table is published before any read
    /// it allows can be made. Does nothing and returns `false` when a newer request has already been answered, or when
    /// the source was told to let go after this one was made.
    @discardableResult
    func apply(_ capabilities: SourceCapabilities, to id: MetricSourceID, ask: Int, at now: Duration?) -> Bool {
        guard ask > appliedAsk[id] ?? 0 else { return false }
        appliedAsk[id] = ask
        timedOutAsks.remove(id)
        unanswered.remove(id)
        let changed = sourceCapabilities[id] != capabilities
        sourceCapabilities[id] = capabilities
        capabilityAsks.setStruggling(id, !capabilities.isAvailable)
        if !capabilities.isAvailable {
            latestSamples[id] = nil
        }
        if let now {
            let wasKnown = schedule.isKnown(id)
            let wasRead = schedule.isScheduled(id)
            let stopped = schedule.set(
                id,
                rule: usedOnlyWhileWatched.contains(id)
                    ? SamplingRule(whileWatched: capabilities.rule.whileWatched, otherwise: nil)
                    : capabilities.rule,
                isActive: capabilities.isAvailable && !hasNothingToRead(id),
                isWatched: attention.isWatched(id),
                at: now
            )
            if stopped {
                closeGap(of: id)
            }
            // A source the answer takes from not read to read, within the run, is read at the next whole second
            // rather than at its next slot, which can be a minute away: a battery found late, a source back at the
            // minute's request, or one watched again after it let go. It is an extra read, under the same bound. An
            // answer that counts from the start needs none: the source is read at once.
            if wasKnown || now > .zero, !wasRead, schedule.isScheduled(id) {
                schedule.readSoon(id, from: now.components.seconds + 1)
            }
        }
        if changed {
            publish(.capabilitiesChanged(id, capabilities))
        }
        // A source that cannot be read has no facts: they are forgotten, after the table that says why.
        if !capabilities.isAvailable {
            forgetFacts(ofUnavailable: id)
        }
        updateFactsOwed(id)
        return true
    }

    /// Acts on the sources' requests as they arrive, until the run is cancelled or its line is closed. A read asked
    /// for now is made at the next whole second. If the notes were already taken once in this second, they are left
    /// for the pass at the next second, and the line stays quiet: notes are taken at most once a second.
    func serveRequests(on line: SourceRequestLine) async {
        for await _ in line.arrivals {
            guard let now = elapsed() else { continue }
            arrivalsServed += 1
            let second = now.components.seconds
            if requestsTakenIn == second {
                requestCheck = second + 1
            } else {
                takeRequests(at: now, readFrom: second + 1)
            }
            wakeIfSooner()
        }
    }

    /// At a pass of the run loop: takes the notes the line has kept quiet about, once their second has come. A read
    /// asked for in them is made in this pass, at the whole second the pass is for.
    func takeRequestsIfDue(at now: Duration) {
        guard let check = requestCheck, check <= now.components.seconds else { return }
        takeRequests(at: now, readFrom: now.components.seconds)
    }

    /// Takes the sources' notes and acts on them. While notes keep coming, the line stays quiet and the run loop
    /// takes them at the next whole second; once a take finds none, the line is armed again, so the next note wakes
    /// the sampler. Either way the sampler wakes for them at most once a second.
    private func takeRequests(at now: Duration, readFrom second: Int64) {
        guard let line = requestLine else { return }
        requestsTakenIn = now.components.seconds
        requestTakes += 1
        let notes = line.take()
        guard !notes.isEmpty else {
            requestCheck = nil
            line.arm()
            return
        }
        for id in order where notes.capabilitiesChanged.contains(id) {
            capabilityAsks.want(id)
        }
        for id in order where notes.factsChanged.contains(id) {
            factAsks.want(id)
        }
        for id in order where notes.readSoon.contains(id) {
            schedule.readSoon(id, from: second)
        }
        requestCheck = now.components.seconds + 1
    }

    // MARK: - At any time

    /// Asks a source again what it can tell, and reads it or stops reading it to match. Returns once a request made
    /// after this call has been answered, the source's request times out, the run stops or the caller is cancelled.
    /// A source used only while watched, and unwatched now, is asked when it next is, and the call does not wait.
    ///
    /// A request already under way leaves one more to follow it. If the first times out, the caller stops waiting
    /// but the second request is still made when it can be. Outside a run nothing is asked and the call returns
    /// at once.
    public func refreshCapabilities(of id: MetricSourceID) async {
        guard sources[id] != nil else { return }
        await askAndWait([id], for: .capabilities)
    }

    /// Asks every source again what it can tell, as `refreshCapabilities(of:)` does for one. Each answer is applied
    /// as it arrives. The call returns once every source has answered or timed out, the run has stopped, or the
    /// caller is cancelled, so a source that never answers holds back no other source's answer. The sampler asks on
    /// its own when a run starts, after a late wakeup, when a source says its capabilities changed, and at a slow
    /// rate while a source is unavailable or failing; this is for a caller that knows of a change the sampler cannot
    /// see.
    public func refreshCapabilities() async {
        await askAndWait(order, for: .capabilities)
    }

    /// Notes a request of a kind to each source, and waits as the refresh calls say.
    func askAndWait(_ ids: [MetricSourceID], for kind: SourceAskKind) async {
        guard requestLine != nil else { return }
        var wanted: [MetricSourceID: Int] = [:]
        for id in ids {
            switch kind {
            case .capabilities:
                let request = capabilityAsks.want(id)
                if !isOverdue(.ask(id)) {
                    wanted[id] = request
                }
            case .facts: wanted[id] = factAsks.want(id)
            }
        }
        wakeIfSooner()
        let key = nextAnswerWaiter
        nextAnswerWaiter += 1
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                if Task.isCancelled || requestLine == nil || hasEnded(wanted, for: kind) {
                    continuation.resume()
                } else {
                    answerWaiters[key] = AnswerWaiter(kind: kind, wanted: wanted, continuation: continuation)
                }
            }
        } onCancel: {
            Task { await self.stopWaitingForAnswers(key) }
        }
    }

    /// A refresh may still need other answers when this call returns. Remove this source from its wait for good,
    /// including a request queued behind the stuck one. The sampler still makes the queued request when it can.
    func timedOut(_ id: MetricSourceID) {
        timedOutAsks.insert(id)
        capabilityAsks.setStruggling(id, true)
        for (key, waiter) in answerWaiters where waiter.kind == .capabilities && waiter.wanted[id] != nil {
            var wanted = waiter.wanted
            wanted[id] = nil
            answerWaiters[key] = AnswerWaiter(kind: .capabilities, wanted: wanted, continuation: waiter.continuation)
        }
        resumeAnswered()
    }

    private func hasEnded(_ wanted: [MetricSourceID: Int], for kind: SourceAskKind) -> Bool {
        let asks = kind == .capabilities ? capabilityAsks : factAsks
        return wanted.allSatisfy { asks.hasEnded($0.value, to: $0.key) }
    }

    /// Lets every caller with nothing left to wait for go on.
    func resumeAnswered() {
        let done = answerWaiters.filter { hasEnded($0.value.wanted, for: $0.value.kind) }
        for key in done.keys {
            answerWaiters.removeValue(forKey: key)?.continuation.resume()
        }
    }

    private func stopWaitingForAnswers(_ key: Int) {
        answerWaiters.removeValue(forKey: key)?.continuation.resume()
    }
}
