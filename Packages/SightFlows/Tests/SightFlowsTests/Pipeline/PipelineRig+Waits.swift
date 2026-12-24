// SPDX-License-Identifier: Apache-2.0

@testable import SightFlows
import SightNet
import Testing

/// How a test waits for the pipeline's tasks. None of the waits gives up by the clock on the wall or by a number of
/// tries, since either says how busy the machine is. Each ends when the test is cancelled, as its time limit does, and
/// then says what it waited for.
extension PipelineRig {
    /// Waits until something is so, with no time passing.
    func eventually(
        _ what: Comment,
        sourceLocation: SourceLocation = #_sourceLocation,
        _ isSo: () async -> Bool
    ) async throws {
        while await !isSo() {
            do {
                try await Task.sleep(for: .milliseconds(1))
            } catch {
                Issue.record(what, sourceLocation: sourceLocation)
                throw error
            }
        }
    }

    /// Moves the clock on in steps of a tenth of a second until something is so, for some seconds of it at the most. It
    /// takes a step only once the pipeline is at rest, so how long the pipeline's tasks take changes nothing. It fails
    /// at once when those seconds are over, or when the pipeline sleeps though something is due.
    func pass(
        _ seconds: Double,
        until what: Comment,
        sourceLocation: SourceLocation = #_sourceLocation,
        _ isSo: () async -> Bool
    ) async throws {
        let end = clock.elapsed + .seconds(seconds)
        while true {
            var due: Duration?
            try await eventually("At rest, before: \(what)", sourceLocation: sourceLocation) {
                due = await nextDue()
                return due != nil
            }
            if let due, due <= clock.elapsed {
                Issue.record("Nothing wakes it for what is due, before: \(what)", sourceLocation: sourceLocation)
                throw CancellationError()
            }
            if await isSo() {
                return
            }
            guard clock.elapsed < end else {
                Issue.record("Not so after \(seconds) seconds: \(what)", sourceLocation: sourceLocation)
                throw CancellationError()
            }
            clock.advance(by: .milliseconds(100))
        }
    }

    /// When something next comes due in a pipeline that has done all it can until the clock moves or the test does
    /// something: every event is taken that there is room for, and no question and no step of the store is under way,
    /// but for one the test holds. `nil` while it still does something. Asking a provider for its counts is not looked
    /// at.
    func nextDue() async -> Duration? {
        // The timer sleeps, and so does the reader of a stream that ended, until it subscribes again.
        let sleepers = clock.sleepers
        guard sleepers.count == (provider.isEnded ? 2 : 1) else { return nil }
        let isProviderRead = provider.isRead
        let isFeedRead = await isFeedRead()
        let isAskHeld = sessions.isAsked
        let isStepHeld = await sink.isHolding
        // Read last, and at once: what the pipeline still does shows here until it is done.
        let core = await pipeline.core
        let isDone = (isProviderRead || !core.canRead(.sampling))
            && (isFeedRead || !core.canReadSessions)
            && (core.asks.asking == nil || isAskHeld)
            && (!core.isStepUnderWay || isStepHeld)
            && !core.hasStep
        // Whoever sleeps has slept all the while, so nothing has set the timer anew.
        return isDone && clock.sleepers == sleepers ? core.nextDue : nil
    }

    /// The store's rows now.
    func rows() async -> [ConnectionID: SinkModel.Row] {
        await sink.model.rows
    }

    /// Whether the pipeline reads the provider's stream live.
    func isLive() async -> Bool {
        await pipeline.core.lanes[.sampling]?.phase == .live
    }

    /// Stops the pipeline, as at a quit unless told otherwise. `nil` when the test was cancelled before it had.
    @discardableResult
    func stop(rebuilding: Bool = false) async -> FlowCompaction? {
        await result(of: Task { await pipeline.stop(rebuilding: rebuilding) })?.get()
    }
}
