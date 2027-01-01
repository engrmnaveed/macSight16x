// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Running one at a time, and time.
extension VitalsSampler {
    // MARK: - One run at a time

    /// Waits until no other run is running, then marks this one as running. False if the task was cancelled first.
    func takeOverRunning() async -> Bool {
        while isRunning {
            if Task.isCancelled {
                return false
            }
            let key = nextRunWaiter
            nextRunWaiter += 1
            await withTaskCancellationHandler {
                await withCheckedContinuation { continuation in
                    runWaiters[key] = continuation
                }
            } onCancel: {
                Task { await self.stopWaiting(key) }
            }
        }
        if Task.isCancelled {
            return false
        }
        isRunning = true
        return true
    }

    private func stopWaiting(_ key: Int) {
        runWaiters.removeValue(forKey: key)?.resume()
    }

    func endRunning() {
        stopAsking()
        isRunning = false
        origin = nil
        nap = nil
        let waiting = runWaiters.values
        runWaiters = [:]
        for continuation in waiting {
            continuation.resume()
        }
    }

    // MARK: - Slots skipped while a read is under way

    func closeGap(of id: MetricSourceID) {
        extend(id, endingAt: observed)
        history.closeGap(of: id)
        let interrupted = slept.remove(id) != nil
        if pending[.read(id)]?.deadline != nil {
            pendingMisses[id, default: []].append(.end(slept: interrupted))
        }
    }

    func missed(_ id: MetricSourceID, from: Int64, until: Int64, reason: GapReason) {
        if reason != .fellBehind {
            recordGap(id, from ..< until, reason)
        } else if !isOverdue(.read(id)) {
            // Publish after the read itself, in time order.
            pendingMisses[id, default: []].append(.slots(from ..< until))
        } else {
            extend(id, from: from)
        }
    }

    func flushMisses(of id: MetricSourceID, including first: Range<Int64>? = nil, reason: GapReason) {
        var span = first
        for next in pendingMisses.removeValue(forKey: id) ?? [] {
            switch next {
            case let .slots(next):
                span = (span?.lowerBound ?? next.lowerBound) ..< max(span?.upperBound ?? 0, next.upperBound)
            case let .end(slept):
                if let span {
                    let end = min(observed, .seconds(span.upperBound))
                    writeGap(id, .seconds(span.lowerBound), end, slept ? .notRunning : reason)
                }
                history.closeGap(of: id)
                span = nil
            }
        }
        guard let span else { return }
        if first != nil {
            extend(id, from: span.lowerBound)
        } else {
            recordGap(id, span, reason)
        }
    }

    func recordGap(_ id: MetricSourceID, _ slots: Range<Int64>, _ reason: GapReason) {
        extend(id, endingAt: .seconds(slots.lowerBound))
        if reason == .sourceFailed, observed < .seconds(slots.upperBound) {
            extend(id, from: slots.lowerBound)
        } else {
            let cause = slept.contains(id) ? GapReason.notRunning : reason
            writeGap(id, .seconds(slots.lowerBound), .seconds(slots.upperBound), cause)
        }
    }

    /// Even a completed failure tells us nothing about time beyond this observation.
    func extend(_ id: MetricSourceID, from: Int64? = nil, endingAt end: Duration? = nil) {
        guard let start = failedThrough[id] ?? from.map(Duration.seconds) else { return }
        writeGap(id, start, end ?? observed, slept.contains(id) ? .notRunning : .sourceFailed)
        failedThrough[id] = end == nil && schedule.isScheduled(id) ? observed : nil
    }

    // MARK: - The time allowed for each call

    enum Call: Hashable {
        case read(MetricSourceID)
        case ask(MetricSourceID)
    }

    struct Pending {
        let task: Task<Void, Never>
        /// Cleared when the deadline has been acted on, even if the source ignores cancellation.
        var deadline: Duration?
        let slots: Range<Int64>?
        var interrupted = false
    }

    /// The run owns these tasks so it can cancel just one. The run loop sleeps until the earliest deadline or
    /// the next slot, whichever comes first. Fifteen seconds allows three standard background intervals.
    func track(_ call: Call, task: Task<Void, Never>, slots: Range<Int64>? = nil) {
        pending[call] = Pending(task: task, deadline: uptime + .seconds(15), slots: slots)
    }

    private var uptime: Duration {
        (clock as? SleepTracking)?.uptime ?? elapsed() ?? .zero
    }

    /// Bracket continuous time with uptime. Disjoint bounds tell us the Mac slept, never where it slept.
    @discardableResult
    func observeWake(retry: Bool = true) -> Duration {
        let before = uptime
        observed = elapsed() ?? .zero
        let lower = observed - uptime
        let upper = observed - before
        // A preemption between clock reads can hide sleep. Try once more, then count uncertainty as sleep.
        let wide = upper - lower > .milliseconds(1)
        guard !(wide && retry) else { return observeWake(retry: false) }
        guard wide || lower > (clockOffset ?? upper) else {
            clockOffset = min(clockOffset ?? upper, upper)
            return before
        }
        clockOffset = wide ? lower : upper
        slept = Set(order.filter(schedule.isScheduled))
        for call in pending.keys {
            pending[call]?.interrupted = true
        }
        for case let .missed(id, from, until, reason) in schedule.steps(at: observed, waking: true) {
            missed(id, from: from, until: until, reason: reason)
        }
        return before
    }

    func isOverdue(_ call: Call) -> Bool {
        pending[call].map { $0.deadline == nil } ?? false
    }

    func expireCalls(at now: Duration) {
        for (call, entry) in pending {
            if let deadline = entry.deadline, deadline <= now {
                giveUp(call, entry)
            }
        }
    }

    private func giveUp(_ call: Call, _ entry: Pending) {
        pending[call]?.deadline = nil
        entry.task.cancel()
        switch call {
        case let .ask(id): timedOut(id)
        case let .read(id):
            capabilityAsks.setStruggling(id, true)
            flushMisses(of: id, including: entry.slots, reason: .sourceFailed)
        }
    }

    /// Check here too. A result can reach the actor before the wakeup for its deadline, especially after sleep.
    func returnedInTime(_ call: Call) -> Bool {
        let now = observeWake()
        defer { pending[call]?.deadline = nil }
        guard let entry = pending[call], let deadline = entry.deadline else {
            if case let .read(id) = call {
                extend(id)
            }
            return false
        }
        // Replan a sleep that was shortened for this call alone.
        if sleepLimit == deadline {
            nap?.task.cancel()
        }
        guard now < deadline else {
            giveUp(call, entry)
            return false
        }
        if case let .read(id) = call, entry.interrupted {
            flushMisses(of: id, including: entry.slots, reason: .notRunning)
            return false
        }
        return true
    }

    /// Cancel them all before waiting for any. No call can outlive the run or overlap one in the next run.
    func cancelCalls() async {
        let tasks = pending.values.map(\.task)
        tasks.forEach { $0.cancel() }
        for task in tasks {
            await task.value
        }
    }

    // MARK: - Time

    /// The time since the run in progress started, or `nil` when no run is in progress.
    func elapsed() -> Duration? {
        origin.map { $0.duration(to: clock.now) }
    }

    /// A deadline before the next slot shortens the sleep. When the call returns in time, extend that sleep
    /// without another pass through the sources. Only new work, a wakeup or cancellation needs a pass.
    func sleep(until scheduled: SamplerClock.Instant) async -> SamplerClock.Instant {
        while true {
            let limit = pending.values.lazy.compactMap(\.deadline).min()
            let due = limit.map { clock.now.advanced(by: $0 - uptime) } ?? scheduled
            let deadline = min(scheduled, due)
            sleepLimit = due < scheduled ? limit : nil
            await rest(until: deadline)
            if Task.isCancelled || clock.now >= deadline {
                return deadline
            }
            if let origin, let next = nextWake(), origin.advanced(by: .seconds(next)) < scheduled {
                return deadline
            }
        }
    }

    private func rest(until deadline: SamplerClock.Instant) async {
        let clock = clock
        let task = Task<Void, Never> {
            try? await clock.sleep(until: deadline, tolerance: Self.wakeTolerance)
        }
        nap = (task, deadline)
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        nap = nil
    }

    /// Ends the run loop's sleep when something is due before it would end: a read, a request whose second has
    /// come, or a slow request, sooner than the sleep was set for.
    func wakeIfSooner() {
        guard let origin, let nap, let next = nextWake(), origin.advanced(by: .seconds(next)) < nap.until else {
            return
        }
        nap.task.cancel()
    }
}
