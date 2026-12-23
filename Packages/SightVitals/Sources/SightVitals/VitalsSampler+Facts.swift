// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What the sources can tell that is not a number changing over time: read when it may have changed, kept, and given
/// to screens without touching the system (docs/engineering/architecture.md §6.4).
///
/// Facts are read under the same rules as capabilities: every read is a task of the run, counted in `factAsks`, so
/// at most one read of a source's facts is under way and one more remembered, a source's facts are read at most once
/// in any whole second, an older answer never replaces a newer one, and a source whose last facts read did not work
/// has them read again on the whole minutes of the run.
extension VitalsSampler {
    private static var factsLog: SightLog {
        SightLog(.vitals)
    }

    // MARK: - While a run lasts

    /// Starts a facts read for each source waiting for one that may be read now, each in its own task of the run, so
    /// a read that never returns holds only its own source's facts. A source that is not read, because it is
    /// unavailable, or because it has let go and not answered since, has its facts read only once an answer says it is
    /// available again: a request for them ends at once.
    func startFactReads(at now: Duration, in group: inout DiscardingTaskGroup) {
        factAsks.recheck(at: now)
        guard let requestLine else { return }
        var endedUnread = false
        defer {
            if endedUnread {
                resumeAnswered()
            }
        }
        for id in factAsks.start(at: now) {
            guard let source = sources[id], sourceCapabilities[id]?.isAvailable == true, !unanswered.contains(id) else {
                factAsks.finished(id)
                endedUnread = true
                continue
            }
            factAskCount += 1
            let ask = factAskCount
            group.addTask {
                let result = await Self.readFacts(of: source)
                await self.factsAnswered(id, ask: ask, with: result, on: requestLine)
            }
        }
    }

    private static func readFacts(of source: any MetricSource) async -> Result<(any VitalsFacts)?, SampleFailure> {
        do {
            return try await .success(source.readFacts())
        } catch {
            return .failure(error)
        }
    }

    /// Keeps what a facts read returned, and says so when it changed. Dropped once the run has been stopped, for a
    /// read that began before the source was last unavailable, and when a newer read was applied already. That drops
    /// every read that ends while its source is unavailable: no read starts then, and losing the source marks every
    /// read begun until then as applied (`forgetFacts(ofUnavailable:)`). A read that failed leaves the facts the run
    /// has: one failed read is no reason to forget them, but the source is owed a read that works, at the minute.
    private func factsAnswered(
        _ id: MetricSourceID,
        ask: Int,
        with result: Result<(any VitalsFacts)?, SampleFailure>,
        on line: SourceRequestLine
    ) {
        factAsks.finished(id)
        defer {
            resumeAnswered()
            wakeIfSooner()
        }
        guard !Task.isCancelled, requestLine === line, ask > appliedFactAsk[id] ?? 0 else { return }
        if keep(result, of: id, ask: ask) {
            factsReadFailed.remove(id)
        } else {
            factsReadFailed.insert(id)
        }
        updateFactsOwed(id)
    }

    /// Keeps the facts a read returned, and says whether the read worked: one that failed, or that returned another
    /// source's facts, did not.
    private func keep(_ result: Result<(any VitalsFacts)?, SampleFailure>, of id: MetricSourceID, ask: Int) -> Bool {
        guard case let .success(facts) = result else { return false }
        guard let facts else {
            // The source has none, which is news unless it said so before: facts it had are forgotten, and a first
            // answer takes `facts(_:)` from `notReported` to `notCovered`, so a screen waiting for one has it. A source
            // with facts is never among those without.
            appliedFactAsk[id] = ask
            factValues[id] = nil
            if sourcesWithoutFacts.insert(id).inserted {
                publish(.factsChanged(id))
            }
            return true
        }
        guard type(of: facts).source == id else {
            Self.factsLog.error("Dropped facts of another source, read from \(id.text)")
            return false
        }
        appliedFactAsk[id] = ask
        sourcesWithoutFacts.remove(id)
        if let kept = factValues[id], kept.isSame(as: facts) {
            return true
        }
        factValues[id] = facts
        publish(.factsChanged(id))
        return true
    }

    /// Says whether a source is owed its facts: it is available, and its last facts read in this run, since the source
    /// was last unavailable, did not work, so none has worked since the run began, since the source came back, or
    /// since the last that did. Its facts are then read again on the whole minutes of the run, as a struggling source
    /// is asked again for its capabilities (docs/engineering/architecture.md §6.2), until a read works. A read under
    /// way is not counted as owed until it ends: a source whose reads return is never woken for at the minute, and one
    /// that never returns holds only itself.
    func updateFactsOwed(_ id: MetricSourceID) {
        let isAvailable = sourceCapabilities[id]?.isAvailable == true
        factAsks.setStruggling(id, isAvailable && factsReadFailed.contains(id))
    }

    /// Forgets the facts of a source that is no longer available, and says so if it had any. A facts read under way
    /// now began before the source was lost, so its answer is never applied, even when it comes after the source is
    /// back: the source's facts are read again once it is. A read that failed before the loss is forgotten too, so
    /// the source owes none: the read made when it is back is the one that counts, once it has ended.
    func forgetFacts(ofUnavailable id: MetricSourceID) {
        appliedFactAsk[id] = factAskCount
        factsReadFailed.remove(id)
        if factValues.removeValue(forKey: id) != nil {
            publish(.factsChanged(id))
        }
    }

    // MARK: - At any time

    /// A source's facts as last read. Never touches the system. `notCovered` when there is no such source here, when
    /// it is unavailable, or when it said it has none; `notReported` when they have not been read yet. When a run
    /// starts, the facts the previous run read are given until the new run has read them, or until an answer says the
    /// source is unavailable.
    public func facts<Facts: VitalsFacts>(_: Facts.Type) -> Observed<Facts> {
        let id = Facts.source
        guard sources[id] != nil else { return .unknown(.notCovered) }
        guard let capabilities = sourceCapabilities[id] else { return .unknown(.notReported) }
        guard capabilities.isAvailable else { return .unknown(.notCovered) }
        if let facts = factValues[id] {
            guard let facts = facts as? Facts else { return .unknown(.notCovered) }
            return .known(facts)
        }
        return sourcesWithoutFacts.contains(id) ? .unknown(.notCovered) : .unknown(.notReported)
    }

    /// Reads a source's facts again. Returns once a read made after this call has ended, or once the run has stopped,
    /// or once the caller is cancelled. The read is one of the run's, under the same limit as every other; outside a
    /// run nothing is read and the call returns at once, and a source that is unavailable is not read: the call
    /// returns once its turn has come. For a caller that knows of a change the sampler cannot see.
    public func refreshFacts(of id: MetricSourceID) async {
        guard sources[id] != nil else { return }
        await askAndWait([id], for: .facts)
    }

    /// Reads every source's facts again, as `refreshFacts(of:)` does for one, applying each as it arrives.
    public func refreshFacts() async {
        await askAndWait(order, for: .facts)
    }
}

extension VitalsFacts {
    /// Whether another source's facts are these, of the same type and equal.
    func isSame(as other: any VitalsFacts) -> Bool {
        (other as? Self) == self
    }
}
