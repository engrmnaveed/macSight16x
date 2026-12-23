// SPDX-License-Identifier: Apache-2.0

/// Leaving alone, while nobody looks at them, the sources that are used only while watched
/// (`MetricSource.isUsedOnlyWhileWatched`).
///
/// Such a source rests unless it is watched: no request to it starts, whatever the reason, so nothing is called on it
/// before it is first watched, after a wake with nobody watching, or at the minute. When the watching stops it rests at
/// once, and is told to let go of what it holds a little later, so a view that closes and opens again at once does not
/// pay twice.
extension VitalsSampler {
    /// How long after the watching stopped a source used only while watched is told to let go of what it holds.
    static var letGoDelay: Duration {
        .seconds(10)
    }

    /// At the start of a run: lets those sources rest that nobody is looking at.
    func beginResting() {
        letGoAt = [:]
        for id in usedOnlyWhileWatched where !attention.isWatched(id) {
            capabilityAsks.rest(id)
            factAsks.rest(id)
        }
    }

    /// Follows a change of what is watched, `now` into the run. A source watched again before it has let go goes on
    /// where it was; one that has let go, or was never asked, is asked what it can tell.
    func followAttention(at now: Duration) {
        for id in usedOnlyWhileWatched {
            if attention.isWatched(id) {
                letGoAt[id] = nil
                capabilityAsks.wake(id)
                factAsks.wake(id)
            } else if capabilityAsks.rest(id) {
                factAsks.rest(id)
                letGoAt[id] = (now + Self.letGoDelay).components.seconds
            }
        }
        // A caller waiting for an answer from a source that now rests waits no longer.
        resumeAnswered()
    }

    /// Tells each source whose time has come to let go, in a task of its own. It is not read again before it has
    /// answered a new request, and that request waits until it has let go. A request that never returns does not keep
    /// it from being told.
    func startLettingGo(at now: Duration, in group: inout DiscardingTaskGroup) {
        for (id, second) in letGoAt where second <= now.components.seconds {
            letGoAt[id] = nil
            schedule.deactivate(id, at: now)
            capabilityAsks.want(id)
            guard let source = sources[id] else { continue }
            let holdsNextRequest = capabilityAsks.hold(id)
            group.addTask {
                await source.letGo()
                if holdsNextRequest {
                    await self.hasLetGo(id)
                }
            }
        }
    }

    private func hasLetGo(_ id: MetricSourceID) {
        capabilityAsks.finished(id)
        resumeAnswered()
        wakeIfSooner()
    }

    /// Whether a source has been told to let go, or was never asked, and has not been watched since.
    func hasNothingToRead(_ id: MetricSourceID) -> Bool {
        capabilityAsks.isResting(id) && letGoAt[id] == nil
    }

    /// At the end of a run: tells every source of this kind that the run used to let go, watched or not.
    func letGoOfAll() async {
        letGoAt = [:]
        for id in usedOnlyWhileWatched where connected.contains(id) {
            await sources[id]?.letGo()
        }
    }
}
