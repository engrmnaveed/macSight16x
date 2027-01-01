// SPDX-License-Identifier: Apache-2.0

/// Forgetting what was recorded, as when the person erases what Sight has stored
/// (docs/engineering/architecture.md §6.4).
public extension VitalsSampler {
    /// Forgets every reading and every gap from before now, and goes on reading if it is running. Its subscribers are
    /// told (`VitalsUpdate.historyErased`), after all that was recorded before and ahead of all that comes later.
    ///
    /// Nothing from before comes back, however the Mac's clock is set meanwhile: a read that began before and ends
    /// after leaves no reading and breaks the rate once. Otherwise the previous baseline stands.
    /// A gap that began before is recorded from this moment on.
    ///
    /// Every source that is read now is read at the next whole second, so that nothing stays without a reading until
    /// its own slot, which can be a minute away. What each source can tell and its facts are kept: they say how the
    /// Mac is now, not how it was.
    func eraseHistory() {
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
}
