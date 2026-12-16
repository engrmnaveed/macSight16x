// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

// MARK: - The fork watch

public extension SamplingProvider {
    /// What the fork watch watches and polls now, and its counts.
    var forkWatchState: ForkWatchState {
        core.forkWatch
    }
}

extension SamplingProvider {
    /// The fork watch received a notice while none waited.
    func noticesArrived() async {
        noticesWaiting = true
        await runRounds()
    }

    /// Runs the fork watch's rounds while one is due and no look is under way or waits, then sets the poll timer for
    /// the next. Only one caller runs them at a time; another finds them running, and the one running takes what it
    /// asked for at its next round. The notices are taken from the watch only while the budget holds a fork's round:
    /// left with it, they wake the provider no more, and the poll timer takes them once the budget has refilled. After
    /// a look that failed they stay with the watch, with no round and no poll timer, until a look completes: its end
    /// runs the rounds.
    func runRounds() async {
        guard !isPumping else { return }
        isPumping = true
        defer {
            isPumping = false
            armPoll()
        }
        while isOn, looksWaiting == 0, !core.isLookUnderWay {
            let now = elapsed()
            if core.takesNotices(at: now, waiting: noticesWaiting) {
                noticesWaiting = false
                core.noteForkNotices(forkWatch.takeNotices())
            }
            guard let plan = core.beginWatchRound(at: now) else { break }
            roundInFlight = true
            let read = await roundQueue.perform { [processes, sockets, forkWatch] in
                WatchRoundReading.read(plan, processes: processes, sockets: sockets, watch: forkWatch)
            }
            // A look that came due during the round waits for it: the round's end is the end of the work before it.
            let completion = core.completeWatchRound(
                plan,
                read: read,
                signatures: signing.signatures(),
                endedAt: elapsed(),
                heldLook: looksWaiting > 0
            )
            roundInFlight = false
            let waiting = lookWaiters
            lookWaiters = []
            waiting.forEach { $0.resume() }
            signing.forget(completion.released)
            stopWatching(completion.stops)
            dropReleasedSubscribers()
            wakeWaiters()
        }
    }

    /// Stops watching these processes.
    func stopWatching(_ keys: [ProcessKey]) {
        for key in keys {
            forkWatch.stopWatching(key)
        }
    }

    /// Sets the fork watch's poll timer for the next round due, in place of any set before: none while a look is under
    /// way or waits, or after a look that failed until one completes (a look's end runs the rounds), or when nothing is
    /// due. A timer already set for that very time is kept.
    /// It runs at the default priority, above the looks' utility: a child lives tens of milliseconds, and a timer of
    /// the lowest priorities may be put off by more than that. Not above it, so the watch never runs ahead of the
    /// person's own work, which runs at that priority too.
    func armPoll() {
        guard isOn, looksWaiting == 0, !core.isLookUnderWay,
              let due = core.nextWatchDue(noticesWaiting: noticesWaiting)
        else {
            disarmPoll()
            return
        }
        let deadline = core.time.origin + max(.zero, due)
        if poll != nil, pollDeadline == deadline {
            return
        }
        disarmPoll()
        pollDeadline = deadline
        let number = pollNumber
        poll = Task(priority: .medium) { [weak self, clock] in
            do {
                try await clock.sleep(until: deadline, tolerance: Self.pollLeeway)
            } catch {
                return
            }
            await self?.pollFired(number)
        }
    }

    /// Cancels the poll timer set now, if any.
    func disarmPoll() {
        poll?.cancel()
        poll = nil
        pollDeadline = nil
        pollNumber &+= 1
    }

    /// The poll timer set with `number` fired: unless another was set in its place, the rounds run.
    func pollFired(_ number: UInt64) async {
        guard number == pollNumber else { return }
        poll = nil
        pollDeadline = nil
        await runRounds()
    }
}
