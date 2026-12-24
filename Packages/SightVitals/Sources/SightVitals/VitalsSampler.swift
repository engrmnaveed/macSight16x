// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Reads every vitals source on its schedule and keeps the last hour of what they return.
///
/// Start it with `run()` in a task and stop it by cancelling the task. Everything else can be called at any time,
/// before, during or after a run; the refresh calls ask only while a run is in progress. How it schedules is in
/// docs/engineering/architecture.md §6.3.
///
/// The type is spread over seven files. This one holds its state, the run loop and what a read's result does.
/// `VitalsSampler+Asking.swift` asks the sources what they can tell, `VitalsSampler+Facts.swift` reads and keeps
/// their facts, `VitalsSampler+Resting.swift` leaves alone those used only while watched,
/// `VitalsSampler+Running.swift` keeps runs one at a time and tells the time, `VitalsSampler+Reading.swift` is the
/// read side of `VitalsProvider`, and `VitalsSampler+Erasing.swift` forgets what was recorded. Swift has no access
/// level for "this type's own files", so what those files share is internal rather than private. Nothing outside the
/// seven files touches it.
public actor VitalsSampler<SamplerClock: VitalsClock>: VitalsProvider {
    /// How many updates a subscriber can fall behind before it loses the oldest of them.
    public static var updateBufferLimit: Int {
        1024
    }

    /// How often a source that is unavailable, or whose last read failed, is asked again what it can tell.
    public static var unavailableRecheck: Duration {
        .seconds(CapabilityAsks.recheckSeconds)
    }

    /// How late a wakeup must come for every source to be asked again what it can tell: the Mac slept, or the
    /// process was held, for at least this long.
    public static var lateWake: Duration {
        .seconds(5)
    }

    /// How late a wakeup may come, so the system can group it with others.
    static var wakeTolerance: Duration {
        .milliseconds(100)
    }

    /// How long to sleep when nothing is due at all.
    private static var idleWait: Duration {
        .seconds(3600)
    }

    private static var log: SightLog {
        SightLog(.vitals)
    }

    // What is recorded, and the clock to date it by.
    let clock: SamplerClock
    var sourceCapabilities: [MetricSourceID: SourceCapabilities] = [:]
    var history = MetricHistory()
    var latestSamples: [MetricSourceID: MetricSample] = [:]
    /// How often what was recorded has been erased, by which a read from before is told apart, and when it last was.
    var eraseCount = 0
    var erasedAt: SamplerClock.Instant?
    var subscribers: [Int: AsyncStream<VitalsUpdate>.Continuation] = [:]
    var nextSubscriber = 0

    let sources: [MetricSourceID: any MetricSource]
    let order: [MetricSourceID]
    /// The sources left alone unless they are watched, in order, and for each that is no longer watched, the whole
    /// second at which it is told to let go of what it holds.
    let usedOnlyWhileWatched: [MetricSourceID]
    var letGoAt: [MetricSourceID: Int64] = [:]
    /// Those of them that have not answered a request made since the run started, or since they were last told to let
    /// go. What they could tell before is kept, but they hold nothing to read.
    var unanswered: Set<MetricSourceID> = []
    /// How often each of them was told to let go while a run went on, by which a read from before is told apart.
    var letGoCount: [MetricSourceID: Int] = [:]

    /// Each request for capabilities is numbered, so an older answer never replaces a newer one.
    var askCount = 0
    var appliedAsk: [MetricSourceID: Int] = [:]
    /// Which sources are to be asked again, and which are being asked.
    var capabilityAsks = CapabilityAsks()
    /// Where the sources of the run in progress leave their requests, or `nil` when no run is in progress.
    var requestLine: SourceRequestLine?
    /// The sources that have been handed this run's `SourceRequests`.
    var connected: Set<MetricSourceID> = []
    /// The whole second at which the run loop takes the sources' notes itself, set while notes keep coming: the
    /// line stays quiet meanwhile, so a storm of calls wakes the sampler at most once a second.
    var requestCheck: Int64?
    /// The whole second in which the sampler last took the sources' notes.
    var requestsTakenIn: Int64?
    /// How many arrivals on the line the sampler has served, and how many times it has taken the notes. Internal,
    /// and kept only for the tests and measurements that count the sampler's wakeups.
    var arrivalsServed = 0
    var requestTakes = 0
    /// Callers of the refresh calls, each waiting for the requests it noted: of which kind, and by source, the number
    /// of the request.
    var answerWaiters: [Int: AnswerWaiter] = [:]
    var nextAnswerWaiter = 0

    /// Which sources' facts are to be read, and which are being read: under the same rules as requests for
    /// capabilities, a source that is owed its facts read again at the minute.
    var factAsks = CapabilityAsks()
    /// The sources whose last facts read in this run, since they were last unavailable, did not work: it failed, or
    /// gave another source's facts.
    var factsReadFailed: Set<MetricSourceID> = []
    /// Each facts read is numbered, so an older answer never replaces a newer one.
    var factAskCount = 0
    var appliedFactAsk: [MetricSourceID: Int] = [:]
    /// Each source's facts as last read, and the sources that said they have none.
    var factValues: [MetricSourceID: any VitalsFacts] = [:]
    var sourcesWithoutFacts: Set<MetricSourceID> = []

    var attention = VitalsAttention.background
    var schedule = SamplingSchedule()
    /// The slots each source skipped while its read ran: from the start of the first to the end of the last.
    private var pendingMisses: [MetricSourceID: (from: Int64, until: Int64)] = [:]

    var isRunning = false
    var runWaiters: [Int: CheckedContinuation<Void, Never>] = [:]
    var nextRunWaiter = 0
    var origin: SamplerClock.Instant?
    var nap: (task: Task<Void, Never>, until: SamplerClock.Instant)?

    /// Makes a sampler for these sources on this clock. Of two sources with the same identifier, the first is kept and
    /// the second is never read.
    public init(sources: [any MetricSource], clock: SamplerClock) {
        var byID: [MetricSourceID: any MetricSource] = [:]
        var order: [MetricSourceID] = []
        for source in sources where byID[source.id] == nil {
            byID[source.id] = source
            order.append(source.id)
        }
        self.sources = byID
        self.order = order
        usedOnlyWhileWatched = order.filter { byID[$0]?.isUsedOnlyWhileWatched == true }
        self.clock = clock
    }

    // MARK: - Running

    /// Asks every source for its capabilities, and reads each on schedule from the moment it has answered, until the
    /// task is cancelled. A source that is used only while watched is first asked when it is first watched.
    ///
    /// A run does not wait for every source's answer before it reads the first: a source that never answers holds
    /// only itself. One run at a time: a run started while another is still running waits for it to end, so stopping
    /// and starting again at once works. After a cancel, a run returns when the reads, the requests for capabilities
    /// and the facts reads in progress have returned.
    public func run() async {
        guard await takeOverRunning() else { return }
        defer { endRunning() }
        let start = clock.now
        recordRestart(at: clock.date(at: start))
        origin = start
        schedule = SamplingSchedule()
        pendingMisses = [:]
        let line = beginAsking()

        await withDiscardingTaskGroup { group in
            group.addTask { await self.serveRequests(on: line) }
            while !Task.isCancelled {
                let now = start.duration(to: clock.now)
                takeRequestsIfDue(at: now)
                startLettingGo(at: now, in: &group)
                startAsks(at: now, in: &group)
                startFactReads(at: now, in: &group)
                for step in schedule.steps(at: now) {
                    switch step {
                    case let .read(id, slot):
                        // The slot ends where the next one starts, at the interval in force now. A source that is
                        // read always has an interval; the grid's one second stands in, so no gap can be empty.
                        startRead(of: id, standingFor: slot ..< slot + (schedule.interval(of: id) ?? 1), in: &group)
                    case let .extraRead(id, from, until):
                        startRead(of: id, standingFor: from ..< until, in: &group)
                    case let .missed(id, from, until, reason):
                        missed(id, from: from, until: until, reason: reason)
                    }
                }
                let deadline = nextWake().map { start.advanced(by: .seconds($0)) }
                    ?? clock.now.advanced(by: Self.idleWait)
                await sleep(until: deadline)
                let late = deadline.duration(to: clock.now)
                if late > Self.lateWake {
                    // The Mac slept, or the process was held: what a source can tell may have changed meanwhile.
                    Self.log.notice("Woke \(late.components.seconds, privacy: .public) s late: asking every source")
                    askEverySource()
                }
            }
            // Cancelled: nothing more is asked or applied, and callers waiting for answers go on, while the reads and
            // requests in progress are let to return.
            stopAsking()
        }
        await letGoOfAll()
    }

    /// Says which sources someone is looking at. A watched source is read more often from now on, and one that is used
    /// only while watched is used from now on, or let go of soon.
    public func setAttention(_ attention: VitalsAttention) {
        self.attention = attention
        guard let now = elapsed() else { return }
        for source in schedule.setWatched(attention.watched, at: now) {
            history.closeGap(of: source)
        }
        followAttention(at: now)
        wakeIfSooner()
    }

    /// The next time anything is due, in whole seconds since the run started: a read, a request waiting for its
    /// second, a slow request to a source that is unavailable or failing, a facts read waiting for its second or
    /// owed at the minute, notes to take, or a source to tell to let go. `nil` when nothing is.
    func nextWake() -> Int64? {
        [
            schedule.nextWake(),
            capabilityAsks.nextStart(),
            capabilityAsks.nextRecheck(),
            factAsks.nextStart(),
            factAsks.nextRecheck(),
            requestCheck,
            letGoAt.values.min(),
        ]
        .compactMap(\.self).min()
    }

    // MARK: - Steps

    /// Starts a read of a source in its own task of the run. `slots` is what a failure stands for, in seconds since
    /// the run started.
    private func startRead(
        of id: MetricSourceID,
        standingFor slots: Range<Int64>,
        in group: inout DiscardingTaskGroup
    ) {
        guard let source = sources[id] else { return }
        let continuity = schedule.continuity(of: id)
        let context = SampleContext(
            time: clock.date(at: clock.now),
            sincePrevious: continuity?.sincePrevious,
            isContinuous: continuity?.isContinuous ?? false
        )
        let start = ReadStart(time: context.time, letGos: letGoCount[id], erases: eraseCount)
        group.addTask {
            let result = await Self.read(source, context)
            await self.finish(id, slot: slots, startedAt: start, with: result)
        }
    }

    /// When a read began, and how often its source had been told to let go, and what was recorded been erased, by then.
    private struct ReadStart {
        let time: Date
        let letGos: Int?
        let erases: Int
    }

    private static func read(
        _ source: any MetricSource,
        _ context: SampleContext
    ) async -> Result<MetricReadings, SampleFailure> {
        do {
            return try await .success(source.sample(context: context))
        } catch {
            return .failure(error)
        }
    }

    /// Records what a read returned. A read that failed is a gap over what it stood for, `slot`, in seconds since the
    /// run started: its slot, or for an extra read the rest of the slot it fell in. So a gap is never of zero
    /// length, and it ends where the next read was due when it was recorded. A read that comes sooner, one a source
    /// asked for or one after a change of rate, ends the gap there; the gap already published is not rewritten.
    private func finish(
        _ id: MetricSourceID,
        slot: Range<Int64>,
        startedAt start: ReadStart,
        with result: Result<MetricReadings, SampleFailure>
    ) {
        let now = elapsed()
        switch result {
        case let .success(readings):
            schedule.finishedReading(id, succeeded: true, at: now)
            if let allowed = allowed(readings, of: id) {
                // Only a sample that is kept shows the source is well. One that came back after the source became
                // unavailable changes nothing: the source is still asked again at the minute.
                capabilityAsks.setStruggling(id, false)
                // A read from before an erase is of what was erased.
                if start.erases == eraseCount {
                    let sample = MetricSample(source: id, time: start.time, readings: allowed)
                    history.record(sample)
                    latestSamples[id] = sample
                    publish(.sampled(sample))
                }
            }
        case .failure(.readFailed):
            schedule.finishedReading(id, succeeded: false, at: now)
            capabilityAsks.setStruggling(id, true)
            recordGap(of: id, from: slot.lowerBound, until: slot.upperBound, reason: .sourceFailed)
        case let .failure(.unavailable(reason)):
            schedule.finishedReading(id, succeeded: false, at: now)
            recordGap(of: id, from: slot.lowerBound, until: slot.upperBound, reason: .sourceFailed)
            // Said by a read from before the source was told to let go, this is void, as an answer from before is: the
            // source is asked anew, or has been by now.
            if letGoCount[id] == start.letGos {
                apply(.unavailable(reason), to: id, ask: nextAsk(), at: elapsed())
            }
        }
        if let skipped = pendingMisses.removeValue(forKey: id) {
            recordGap(of: id, from: skipped.from, until: skipped.until, reason: .fellBehind)
        }
        // An extra read asked for while this one ran is now due.
        wakeIfSooner()
    }

    /// The readings of a source that the capabilities applied now allow, so that nothing recorded or published
    /// contradicts that table, which was published before it: a value for a metric the table says the source cannot
    /// know is left out, and so is `notCovered` for a metric it covers. `nil` when the source is unavailable by now,
    /// and nothing of the sample is kept. A reading left out is a reason to ask the source again: it is out of step
    /// with its table.
    private func allowed(_ readings: MetricReadings, of id: MetricSourceID) -> MetricReadings? {
        guard let table = sourceCapabilities[id], table.isAvailable else {
            Self.log.notice("Dropped \(readings.count, privacy: .public) readings: \(id.text) is unavailable")
            return nil
        }
        // The usual case: every reading is allowed, and nothing is copied.
        if readings.allSatisfy({ table.allows($0.value, for: $0.key.name) }) {
            return readings
        }
        let kept = readings.filter { table.allows($0.value, for: $0.key.name) }
        // Logged when the drop leads to a request, at most once a minute for each source, not on every read.
        if let now = elapsed(), capabilityAsks.wantAfterDrop(id, at: now) {
            let dropped = readings.count - kept.count
            Self.log.notice("Dropped \(dropped, privacy: .public) readings the table of \(id.text) does not allow")
            wakeIfSooner()
        }
        return kept
    }

    /// Takes note of slots that passed without a read. They end at `until`, the start of the slot after the last.
    private func missed(_ id: MetricSourceID, from: Int64, until: Int64, reason: GapReason) {
        if reason == .fellBehind {
            // Recorded when the read in progress ends, so the source's updates stay in time order.
            let earlier = pendingMisses[id]
            pendingMisses[id] = (min(earlier?.from ?? from, from), max(earlier?.until ?? until, until))
        } else {
            recordGap(of: id, from: from, until: until, reason: reason)
        }
    }

    /// Records the gap that slots without a reading stand for: from the start of the first to the start of the slot
    /// after the last, both in seconds since the run started.
    private func recordGap(of id: MetricSourceID, from: Int64, until: Int64, reason: GapReason) {
        guard let gap = gap(from: from, until: until, reason: reason) else { return }
        record(gap, of: id)
    }

    /// Records that the sampler was not running between each source's last sample and now, for the sources it was
    /// reading when the previous run stopped.
    private func recordRestart(at restart: Date) {
        for id in order where schedule.isScheduled(id) {
            guard let last = latestSamples[id], last.time < restart,
                  let gap = ObservationGap(from: last.time, to: restart, reason: .notRunning) else { continue }
            record(gap, of: id)
        }
    }

    private func record(_ gap: ObservationGap, of id: MetricSourceID) {
        history.record(gap, of: id)
        publish(.missed(id, gap))
    }

    func publish(_ update: VitalsUpdate) {
        for continuation in subscribers.values {
            continuation.yield(update)
        }
    }

    func nextAsk() -> Int {
        askCount += 1
        return askCount
    }
}

public extension VitalsSampler where SamplerClock == ContinuousClock {
    /// Makes a sampler for these sources on the system's continuous clock, which keeps counting while the Mac sleeps.
    init(sources: [any MetricSource]) {
        self.init(sources: sources, clock: ContinuousClock())
    }
}
