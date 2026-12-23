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
    /// takes a step only once the pipeline is at rest, so how long the pipeline's tasks take changes nothing.
    func pass(
        _ seconds: Double,
        until what: Comment,
        sourceLocation: SourceLocation = #_sourceLocation,
        _ isSo: () async -> Bool
    ) async throws {
        for _ in 0 ..< Int(seconds * 10) {
            try await eventually("At rest, before: \(what)", sourceLocation: sourceLocation, isAtRest)
            if await isSo() {
                return
            }
            clock.advance(by: .milliseconds(100))
        }
        try await eventually(what, sourceLocation: sourceLocation, isSo)
    }

    /// Whether the pipeline has done all it can until the clock moves or the test does something: every event is taken
    /// that there is room for, nothing is due, and no question and no step of the store is under way, but for one the
    /// test holds. Asking a provider for its counts is not looked at.
    private func isAtRest() async -> Bool {
        // The timer sleeps, and so does the reader of a stream that ended, until it subscribes again.
        guard clock.sleepers == (provider.isEnded ? 2 : 1) else { return false }
        let isProviderRead = provider.isRead
        let isFeedRead = sessions.isRead
        let isAskHeld = sessions.isAsked
        let isStepHeld = await sink.isHolding
        // Read last, and at once: what the pipeline still does shows here until it is done.
        let core = await pipeline.core
        return (isProviderRead || !core.canRead(.sampling))
            && (isFeedRead || !core.canReadSessions)
            && (core.asks.asking == nil || isAskHeld)
            && (!core.isStepUnderWay || isStepHeld)
            && !core.hasStep
            && core.nextDue > clock.elapsed
    }

    /// Stops the pipeline. `nil` when the test was cancelled before it had.
    @discardableResult
    func stop() async -> FlowCompaction? {
        await result(of: Task { await pipeline.stop() })?.get()
    }
}
