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

    /// At the start of a run: lets those sources rest that nobody is looking at. None has anything to read before it
    /// has answered in this run, since the run before had each let go.
    func beginResting() {
        letGoAt = [:]
        unanswered = Set(usedOnlyWhileWatched)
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

    /// Tells each source whose time has come to let go, in a task of its own. From then on the order is fixed: it has
    /// let go, it is asked again, it has answered, and only then is it read, for its figures or its facts. The answer
    /// to a request from before is void, however late it comes, and a request that never returns does not keep the
    /// source from being told.
    func startLettingGo(at now: Duration, in group: inout DiscardingTaskGroup) {
        for (id, second) in letGoAt where second <= now.components.seconds {
            letGoAt[id] = nil
            guard let source = sources[id] else { continue }
            schedule.deactivate(id, at: now)
            appliedAsk[id] = askCount
            letGoCount[id, default: 0] += 1
            unanswered.insert(id)
            capabilityAsks.want(id)
            capabilityAsks.hold(id)
            group.addTask {
                await source.letGo()
                await self.hasLetGo(id)
            }
        }
    }

    private func hasLetGo(_ id: MetricSourceID) {
        capabilityAsks.release(id)
        wakeIfSooner()
    }

    /// Whether a source has been told to let go, or was never asked, and has not been watched since.
    func hasNothingToRead(_ id: MetricSourceID) -> Bool {
        capabilityAsks.isResting(id) && letGoAt[id] == nil
    }

    /// At the end of a run: tells every source the run used to let go, watched or not, and of this kind or not. So
    /// nothing stays open in the system while the sampler is stopped.
    func letGoOfAll() async {
        letGoAt = [:]
        for id in order where connected.contains(id) {
            await sources[id]?.letGo()
        }
    }
}
