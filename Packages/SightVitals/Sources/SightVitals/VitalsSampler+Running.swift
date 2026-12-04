// SPDX-License-Identifier: Apache-2.0

import Foundation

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
        endAsking()
        isRunning = false
        origin = nil
        nap = nil
        let waiting = runWaiters.values
        runWaiters = [:]
        for continuation in waiting {
            continuation.resume()
        }
    }

    // MARK: - Time

    /// The time since the run in progress started, or `nil` when no run is in progress.
    func elapsed() -> Duration? {
        origin.map { $0.duration(to: clock.now) }
    }

    func date(ofSlot slot: Int64) -> Date? {
        origin.map { clock.date(at: $0.advanced(by: .seconds(slot))) }
    }

    /// Sleeps until a deadline, or until `wakeIfSooner` finds something due before it.
    func sleep(until deadline: SamplerClock.Instant) async {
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

    /// Ends the run loop's sleep when something is due before it would end: a source waits to be asked, or a read
    /// or a slow request comes sooner than the sleep was set for.
    func wakeIfSooner() {
        guard let origin, let nap else { return }
        if capabilityAsks.hasDue {
            nap.task.cancel()
        } else if let next = nextWake(), origin.advanced(by: .seconds(next)) < nap.until {
            nap.task.cancel()
        }
    }
}
