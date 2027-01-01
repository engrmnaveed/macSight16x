// SPDX-License-Identifier: Apache-2.0

import SightNet

/// What the app asks of a pipeline that runs.
public extension FlowPipeline {
    /// Erases what the store has by the work given, and everything held here with it. Nothing from before comes back:
    /// the providers are read again from then on, under a new run, and a connection first seen earlier is passed over.
    /// If the work throws, nothing here is forgotten, and reading goes on as after a stream that ended.
    ///
    /// So the work may throw only if it erased nothing. Were the runs gone and it threw, the store would refuse what
    /// comes after them until the next start. It waits for what `stop(rebuilding:)` waits for.
    func erase(by work: @Sendable () async throws -> Void) async throws {
        try await erase(by: work, then: { true })
    }

    /// Where a connection whose far end is not stored recently went, if it is open or ended in the last ten minutes. It
    /// is held in memory only.
    func recentFarEnd(of connection: ConnectionID) -> RecentFarEnd? {
        core.settleTail(at: clock.moment)
        let recent = core.tail.farEnd(of: connection)
        return sink.givesFarEnds ? recent : nil
    }

    /// Waits until the store knows this start's run of every provider and has been given the end of what the last
    /// start left, and says whether it came to that. Before it the store follows no correction of the Mac's clock
    /// (docs/engineering/store.md §7), so the app's first pull comes after.
    ///
    /// A refusal ends the wait but cannot count as an open run. Even on success the store may have refused the ends
    /// (tried again after fifteen seconds), and sessions end at the session feed's first marker.
    ///
    /// The runs are opened after the clearing at a start, which can take minutes, and does not end while the disk is
    /// full. So the wait ends at a limit too. It also ends when the pipeline is stopped, or the caller cancelled.
    func waitUntilOpen(atMost limit: Duration) async -> Bool {
        let end = clock.elapsed() + limit
        while !core.isOpen {
            guard isRunning, clock.elapsed() < end else { return false }
            do {
                try await clock.sleep(min(end, clock.elapsed() + core.limits.checkOpening))
            } catch {
                return false
            }
        }
        let written = await writeWhatWaits(atMost: end - clock.elapsed())
        return written && isRunning && core.isOpen && !core.lanes.values.contains { $0.phase == .givenUp }
    }

    /// Writes what waits now, and not at the next regular commit, and comes back when the store has it or did not take
    /// it. So what is read of the store next is as new as what was read of the providers, but for a connection that is
    /// still held since it may turn out a browser's.
    ///
    /// It waits for what the store is doing for the pipeline already. At a start and after a change of the browsers
    /// that can be a clearing, which can take minutes. So it comes back at a limit too, and says whether the store was
    /// done by then. What is written is then written on.
    ///
    /// During a stop or an erase, and before the start, it does nothing and says yes at once. The last batch of a stop
    /// may still be on its way then.
    @discardableResult
    func writeWhatWaits(atMost limit: Duration) async -> Bool {
        guard let writer = commitNow() else { return true }
        let end = clock.elapsed() + limit
        let sleep = clock.sleep
        // Whichever comes first says so. The writer cannot be cancelled and is not waited for after the limit.
        let (answers, answer) = AsyncStream<Bool>.makeStream()
        Task {
            await writer.value
            answer.yield(true)
        }
        let limited = Task {
            try? await sleep(end)
            answer.yield(false)
        }
        defer { limited.cancel() }
        for await isWritten in answers {
            return isWritten
        }
        return false
    }

    /// What it did so far, as numbers.
    var counts: FlowCounts {
        core.counts
    }
}
