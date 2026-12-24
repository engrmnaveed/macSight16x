// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Reads the process list on a schedule and publishes a snapshot after each pass.
///
/// It reads every `SamplingRule.processes.whileWatched` while someone looks at a list of processes, and every
/// `otherwise` while nobody does, so that a list opened later has its rates at once. The next pass is due one interval
/// after the previous one began; a change of attention wakes the schedule, so a list opened late in a long interval
/// is read at once. Rates span two passes with nothing between them: no failed pass, and no wait longer than one and a
/// half times the longer of the two intervals (the Mac asleep, the process held up). Otherwise they are unknown for
/// one pass. It keeps the newest snapshot only, never a history (docs/decisions.md #28).
public actor ProcessSampler<SamplerClock: VitalsClock>: ProcessUsageProvider {
    private struct Read {
        let instant: SamplerClock.Instant
        let interval: Duration
        let pass: ProcessPass
    }

    private let reader: any ProcessUsageReader
    private let clock: SamplerClock
    private let rule: SamplingRule
    private var isWatched = false
    private var lastRead: Read?
    private var lastAttempt: SamplerClock.Instant?
    private var newest: ProcessSnapshot?
    private var runNumber = 0
    private var sleeper: Task<Void, Never>?
    private var subscribers: [Int: AsyncStream<ProcessSnapshot>.Continuation] = [:]
    private var nextSubscriber = 0

    /// Makes a sampler that reads passes from `reader` on `clock`, as often as `rule` says.
    init(reader: any ProcessUsageReader, clock: SamplerClock, rule: SamplingRule = .processes) {
        self.reader = reader
        self.clock = clock
        self.rule = rule
    }

    /// Reads on schedule until the calling task is cancelled. A run that starts while another is going replaces it,
    /// and each run starts a new history, so its first pass has no rates.
    public func run() async {
        runNumber += 1
        let run = runNumber
        lastRead = nil
        lastAttempt = nil
        sleeper?.cancel()
        while !Task.isCancelled, run == runNumber {
            let now = clock.now
            let due = nextRead(at: now)
            if now < due {
                await sleep(until: due)
            } else {
                await read(at: now, run: run)
            }
        }
        // Kept for the next pass's rates, and no pass of this run comes.
        if run == runNumber {
            lastRead = nil
        }
    }

    public func latest() -> ProcessSnapshot? {
        newest
    }

    public func updates() -> AsyncStream<ProcessSnapshot> {
        let (stream, continuation) = AsyncStream.makeStream(
            of: ProcessSnapshot.self,
            bufferingPolicy: .bufferingNewest(1)
        )
        let key = nextSubscriber
        nextSubscriber += 1
        subscribers[key] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.unsubscribe(key) }
        }
        if let newest {
            continuation.yield(newest)
        }
        return stream
    }

    /// Forgets the newest pass and what the reader keeps of it, as when the person erases what Sight has stored. The
    /// sampler runs only while a screen that lists processes is open, so that pass can be hours old. A run that is
    /// going on reads when it would have, and has its rates.
    public func forget() {
        newest = nil
        reader.forget()
    }

    /// Whether it holds anything of a pass: for tests.
    var holdsAPass: Bool {
        newest != nil || lastRead != nil
    }

    public func setWatched(_ watched: Bool) {
        guard watched != isWatched else { return }
        isWatched = watched
        sleeper?.cancel()
    }

    /// When the next pass is due: now if there has been none in this run, one interval after the last one began, or
    /// an hour from now when the rule does not read in the current state (a change of attention wakes it sooner).
    private func nextRead(at now: SamplerClock.Instant) -> SamplerClock.Instant {
        guard let interval = rule.interval(isWatched: isWatched) else {
            return now.advanced(by: SamplingRule.longestInterval)
        }
        return lastAttempt?.advanced(by: interval) ?? now
    }

    private func read(at start: SamplerClock.Instant, run: Int) async {
        let interval = rule.interval(isWatched: isWatched) ?? SamplingRule.longestInterval
        lastAttempt = start
        let since = lastRead.map { $0.instant.duration(to: start) }
        let isContinuous = lastRead.map { last in
            last.instant.duration(to: start) <= max(last.interval, interval) * 3 / 2
        } ?? false
        let context = SampleContext(time: clock.date(at: start), sincePrevious: since, isContinuous: isContinuous)
        let pass: ProcessPass
        do {
            pass = try await reader.read()
        } catch {
            if run == runNumber {
                lastRead = nil
            }
            return
        }
        guard run == runNumber else { return }
        let snapshot = ProcessSnapshotBuilder.snapshot(previous: lastRead?.pass, current: pass, context: context)
        lastRead = Read(instant: start, interval: interval, pass: pass)
        newest = snapshot
        for subscriber in subscribers.values {
            subscriber.yield(snapshot)
        }
    }

    /// Sleeps until `deadline`, or until the calling task is cancelled or attention changes.
    private func sleep(until deadline: SamplerClock.Instant) async {
        let tolerance = (rule.interval(isWatched: isWatched) ?? SamplingRule.longestInterval) / 10
        let task = Task { [clock] in
            _ = try? await clock.sleep(until: deadline, tolerance: tolerance)
        }
        sleeper = task
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        if sleeper == task {
            sleeper = nil
        }
    }

    private func unsubscribe(_ key: Int) {
        subscribers[key] = nil
    }
}

public extension ProcessSampler where SamplerClock == ContinuousClock {
    /// Makes a sampler that reads this Mac's processes through `libproc`, on the system's continuous clock.
    init() {
        self.init(reader: LibprocProcessReader(), clock: ContinuousClock())
    }
}

public extension SamplingRule {
    /// How often the process list is read: every 2 seconds while someone looks at a list of processes, every 30
    /// otherwise (docs/engineering/vitals/processes.md §6).
    static let processes = SamplingRule(whileWatched: .seconds(2), otherwise: .seconds(30))
}
