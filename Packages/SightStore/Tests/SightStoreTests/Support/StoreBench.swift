// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
import SightNet
@testable import SightStore
import Testing

/// The pipeline's core over a real store: a clock moved by hand, made-up processes, and every step taken by the store
/// itself. The core's own tests hold it to a plain model of a store; this holds what it writes to the store's rules.
struct StoreBench {
    /// A moment on the providers' clock, which is not the store's, given in seconds after `Made.time(0)`.
    static func streamTime(_ seconds: Double) -> Date {
        Made.time(seconds - 5000)
    }

    let store: FlowStore
    var core: FlowCore
    var programs: [ProcessKey: PipelineProgram]
    /// The session seam to ask in place of the made-up processes, where a test has a real one.
    var seam: SessionSeam<ToldRecognizer>?
    /// The sample day's processes to ask in their place, where a test lives that day.
    var sample: SampleDayActors?
    /// What each provider says of itself when asked.
    var status = FlowSourceStatus(
        state: .looking, processesOverLimit: .known(0), watchLimited: nil, lookLimited: nil
    )
    /// The pipeline's clock. Its seconds as a number are for the made-up times only: a wait compared as one may never
    /// come due.
    private var elapsed: Duration {
        didSet { time?.clock.advance(by: (elapsed - oldValue) / .seconds(1)) }
    }

    private let sources: [ProviderCapabilities]
    /// The store's clocks, where a test has them. They move with the pipeline's.
    private let time: TimedStore?

    init(
        _ store: FlowStore,
        _ programs: [PipelineProgram],
        sources: [ProviderCapabilities] = [.sampling],
        browsers: BrowserList = PipelineProgram.browsers,
        agents: FlowAgents = .none,
        at now: Double = 0,
        by time: TimedStore? = nil
    ) {
        self.store = store
        self.programs = Dictionary(uniqueKeysWithValues: programs.map { ($0.key, $0) })
        self.sources = sources
        self.time = time
        elapsed = .seconds(now)
        core = FlowCore(
            sources: sources.map(\.provider),
            sessions: .sampling,
            personUserID: 501,
            browsers: browsers,
            agents: agents,
            appStarted: time?.pipeline.appStarted,
            at: FlowMoment(elapsed: .seconds(now), store: time?.pipeline.storeTime() ?? Made.time(now))
        )
    }

    /// The pipeline's clock, in seconds.
    var now: Double {
        elapsed / .seconds(1)
    }

    var moment: FlowMoment {
        FlowMoment(elapsed: elapsed, store: time?.pipeline.storeTime() ?? Made.time(now))
    }

    /// Subscribes to every provider and to the session feed, and gives each opening. Where the feed is given no
    /// session, one is stored as the first connection that names it says.
    mutating func subscribe(_ open: [PipelineFlow] = [], sessions: [AgentSession] = []) async {
        // As the pipeline's readers do: the feed is not read before the store said what the last run left.
        await tick()
        #expect(core.canReadSessions)
        core.subscribedToSessions(streamTime: Self.streamTime(now), at: moment)
        for session in sessions {
            core.take(.opened(session, at: Self.streamTime(now)), at: moment)
        }
        core.take(.resynchronized, at: moment)
        for source in sources {
            core.subscribed(to: source.provider, source, streamTime: Self.streamTime(now), at: moment)
            for flow in open where flow.source == source.provider {
                send(.appeared(flow.record(lastSeen: now)), of: flow)
            }
            if source.interval != nil {
                core.take(.lookedAt(Self.streamTime(now)), from: source.provider, at: moment)
            }
            core.take(.resynchronized, from: source.provider, at: moment)
        }
        await tick()
    }

    mutating func send(_ event: ConnectionEvent, of flow: PipelineFlow) {
        core.take(event, from: flow.source, at: moment)
    }

    /// Some connections appear, and the look that saw them ends.
    mutating func appear(_ flows: PipelineFlow...) async {
        for flow in flows {
            send(.appeared(flow.record(lastSeen: now)), of: flow)
        }
        await endLook()
    }

    mutating func endLook() async {
        core.take(.lookedAt(Self.streamTime(now)), from: .sampling, at: moment)
        await tick()
    }

    /// Moves the clock on, stopping at every moment something is due.
    mutating func pass(_ seconds: Double) async {
        let end = elapsed + .seconds(seconds)
        await tick()
        while core.nextDue > elapsed, core.nextDue <= end {
            elapsed = core.nextDue
            await tick()
        }
        elapsed = end
        await tick()
    }

    /// Does everything that is due now.
    mutating func tick() async {
        core.settle(at: moment)
        while let process = core.takeAsk(at: moment) {
            let answer = seam.map { FlowAnswer(of: process, from: $0) } ?? sample?.answer(of: process)
                ?? programs[process]?.answer(at: now)
            core.take(answer ?? .notYet, of: process, at: moment)
        }
        if core.isPollDue {
            let due = core.takePoll()
            for source in sources where due.contains(source.provider) {
                core.take(source, status, from: source.provider, at: moment)
            }
        }
        await takeSteps()
    }

    /// Writes all that waits, as at the next commit.
    mutating func commit() async {
        core.settle(at: moment)
        core.isCommitDue = true
        await takeSteps()
    }

    /// Sight quits, orderly.
    mutating func quit() async -> FlowCompaction {
        core.quit(at: moment)
        await takeSteps()
        core.countUnsettled()
        return await store.compactIfOwed()
    }

    mutating func takeSteps() async {
        while let step = core.nextStep(at: moment) {
            await core.finish(step, take(step), at: moment)
        }
    }

    private func take(_ step: FlowStep) async -> FlowStepResult {
        do throws(FlowSinkError) {
            switch step {
            case let .scrub(browsers): try await store.scrubFarEnds(of: browsers)
            case .readLeftovers: return try await .leftovers(store.leftOpen())
            case let .openRun(_, run): return try await .opened(store.openRun(run))
            case let .write(batch): try await store.write(batch)
            }
            return .done
        } catch {
            return .failed(error)
        }
    }

    /// Every stored connection, by its identifier.
    func records() async throws -> [ConnectionID: FlowRecord] {
        let records = try await store.changes(after: 0, limit: 10000).records
        return Dictionary(uniqueKeysWithValues: records.map { ($0.facts.connection, $0) })
    }

    func record(_ flow: PipelineFlow) async throws -> FlowRecord {
        try await #require(records()[flow.id])
    }
}
