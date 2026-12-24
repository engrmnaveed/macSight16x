// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Forgetting what was recorded, as when the person erases what Sight has stored
/// (docs/engineering/architecture.md §6.4).
extension VitalsSampler {
    /// Forgets every reading and every gap from before now, and goes on reading if it is running. Its subscribers are
    /// told (`VitalsUpdate.historyErased`), after all that was recorded before and ahead of all that comes later.
    ///
    /// Nothing from before comes back, however the Mac's clock is set meanwhile: a read that began before and ends
    /// after leaves no reading, and a gap that began before is recorded from this moment on. The first rate a source
    /// reads after it is worked out since its read before, as always, so it can stand for up to one interval that
    /// was partly before.
    ///
    /// Every source that is read now is read at the next whole second, so that nothing stays without a reading until
    /// its own slot, which can be a minute away. What each source can tell and its facts are kept: they say how the
    /// Mac is now, not how it was.
    public func eraseHistory() {
        history = MetricHistory()
        latestSamples = [:]
        eraseCount += 1
        erasedAt = clock.now
        publish(.historyErased)
        guard let now = elapsed() else { return }
        for id in order {
            schedule.readSoon(id, from: now.components.seconds + 1)
        }
        wakeIfSooner()
    }

    /// The gap that whole seconds of the run in progress stand for, without what of it was before the last erase, or
    /// `nil` when nothing is left. The erase is found by the clock that only goes forward, not by the Mac's.
    func gap(from: Int64, until: Int64, reason: GapReason) -> ObservationGap? {
        guard let origin else { return nil }
        let end = origin.advanced(by: .seconds(until))
        var start = origin.advanced(by: .seconds(from))
        if let erasedAt, erasedAt > start {
            guard erasedAt < end else { return nil }
            start = erasedAt
        }
        return ObservationGap(from: clock.date(at: start), to: clock.date(at: end), reason: reason)
    }
}
