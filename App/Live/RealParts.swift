// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
import SightExplain
import SightFlows
import SightNet
import SightPresentation
import SightSampling
import SightStore
import SightVitals
import Synchronization

/// One database and one writer for this run, including the minute's jobs and the four readers.
final class LiveStore: Sendable {
    let metrics: MetricsStore
    let flows: FlowStore
    let persons: PersonsBrowserStore
    let answers: ProgramAnswerStore?
    let state = Mutex(State())

    struct State {
        var stopped = false
        var keptClear: Bool?
        var last: DefaultBrowser?
        var pending: DefaultBrowser?
        var noticed: [InstalledApp] = []
        var copies: BrowserLook?
        var made: MadeBrowserList?
        var clearing: Set<PersonsBrowserID> = []
        var days: LiveDays?
    }

    init(database: SightDatabase, classifier: DestinationClassifier, build: String, clock: any StoreClock) {
        metrics = MetricsStore(database: database, clock: clock)
        flows = FlowStore(database: database, classifier: classifier)
        persons = PersonsBrowserStore(database: database, clock: clock)
        answers = ProgramAnswerStore(database: database, build: build, clock: clock)
    }
}

/// Inputs that are outside the recording chain. Tests supply a provider with scripted readers.
struct RealParts: LiveParts {
    struct Place: LivePlace {
        let url: URL
        let copy: OpenCopy
        var mayRecord: Bool {
            copy.mayRecord
        }
    }

    var location: @Sendable () throws -> URL
    let build: String
    let home: ProjectRule
    let person: UInt32
    let makeSampler: @Sendable () -> SamplingProvider
    let apps: any InstalledApps
    let files: @Sendable () -> (registry: [UInt8], browsers: [UInt8])
    let classifier: @Sendable () -> DestinationClassifier
    let vitals: any VitalsProvider
    let history: VitalsHistoryHandle
    let clock: any SamplingClock
    var storeClock: any StoreClock = SystemStoreClock()
    var open: @Sendable (URL) async throws -> SightDatabase = { url in
        let failed = Mutex(false)
        do {
            return try await SightDatabase.open(at: url, onCloseFailure: { failed.withLock { $0 = true } })
        } catch {
            if failed.withLock({ $0 }) {
                throw LiveCloseFailure()
            }
            throw error
        }
    }

    var opening: @Sendable (FlowPipeline, Duration) async -> Bool = { await $0.waitUntilOpen(atMost: $1) }
    var close: @Sendable (SightDatabase) -> Bool = { $0.close() }
    var cleanup: @Sendable (LiveStore) async -> Void = { await $0.flows.retryCleanup() }

    @MainActor static func forLive(_ wiring: VitalsWiring, make: () -> RealParts?) -> RealParts? {
        guard !wiring.isDemo else { return nil }
        return make()
    }

    func elapsed() -> Duration {
        clock.continuousTime()
    }

    func sleep(until moment: Duration) async throws {
        try await clock.sleep(until: moment, tolerance: .zero)
    }

    func takePlace() async throws -> Place {
        let url = try location()
        return try Place(url: url, copy: OpenCopy(beside: url))
    }

    func unavailable() {
        history.close()
    }

    func openStore(in place: Place) async throws -> LiveStore {
        let database = try await open(place.url)
        let store = LiveStore(database: database, classifier: classifier(), build: build, clock: storeClock)
        history.open(store.metrics)
        return store
    }

    func startFlowTime(of store: LiveStore, appStarted: Duration) async throws -> FlowClock {
        try await store.metrics.flowClock(appStarted: appStarted, elapsed: elapsed, sleep: sleep)
    }

    func startSampler(after _: FlowClock) async -> SamplingProvider {
        let provider = makeSampler()
        await provider.switchOn()
        return provider
    }

    func startSessions(_ lists: LiveLists, over sampler: SamplingProvider) async -> AnsweredSessions {
        await AnsweredSessions.start(registry: lists.matcher, answers: lists.answers) { recognizer in
            await SessionService.start(
                provider: sampler, recognizer: recognizer, began: sampler.streamStart, home: home
            )
        }
    }

    func startPipeline(
        _ from: PipelineParts<RealParts>,
        changed: @escaping @Sendable () -> Void
    ) async -> FlowPipeline {
        let provider = from.sampler
        let sessions = from.sessions.service
        let pipeline = FlowPipeline(
            sources: [Self.source(provider)],
            sessions: FlowSessionFeed(
                id: .sampling, sessions: sessions, processes: sessions, streamTime: provider.streamTime
            ),
            sink: from.store.flows,
            clock: from.time,
            personUserID: person,
            browsers: from.lists.made.list,
            agents: from.lists.agents
        )
        await pipeline.start { _ in changed() }
        if from.lists.turn != nil {
            _ = await change(pipeline, from.sessions, to: from.lists)
        }
        return pipeline
    }

    private static func source(_ provider: SamplingProvider) -> FlowSource {
        FlowSource(id: .sampling, provider: provider, streamTime: provider.streamTime, status: {
            let status = await provider.status
            let state: CoverageState = switch status.reading {
            case .off: .switchedOff
            case .stuck, .behind, .notObserving: .overdue
            case .starting, .quiet, .behindCap: .looking
            }
            let capabilities: ProcessCapabilities = await provider.capabilities()
            return FlowSourceStatus(
                state: state, processesOverLimit: FlowFact(capabilities.processesOverLimit),
                watchLimited: status.watchLimited, lookLimited: status.lookLimited
            )
        })
    }

    func waitUntilOpen(_ pipeline: FlowPipeline, atMost limit: Duration) async -> Bool {
        await opening(pipeline, limit)
    }

    func pullEachMinute(into store: LiveStore, then work: @escaping @Sendable () async -> Void) async {
        await store.metrics.run(reading: vitals, afterEachPull: work)
    }

    func writeWhatWaits(_ pipeline: FlowPipeline, atMost limit: Duration) async -> Bool {
        await pipeline.writeWhatWaits(atMost: limit)
    }

    func storeTime(of store: LiveStore) -> Date? {
        guard let moment = store.flows.database.storeTime, moment.isSettled else { return nil }
        return moment.time
    }

    func runJobs(in store: LiveStore, at time: Date) async {
        try? await store.flows.runJobs(at: time)
    }

    func retryCleanup(in store: LiveStore) async {
        await cleanup(store)
    }

    func stopChanges(in store: LiveStore?) {
        guard let store else { return }
        store.state.withLock { $0.stopped = true }
        if store.flows.hold != nil {
            _ = store.flows.holdWriting()
        }
    }

    func prepareToQuit(_ store: LiveStore, rebuilding: Bool) async {
        await store.flows.prepareToQuit(rebuilding: rebuilding)
    }

    func stopPipeline(_ pipeline: FlowPipeline, rebuilding: Bool) async -> Bool {
        switch await pipeline.stop(rebuilding: rebuilding) {
        case .done, .notOwed: false
        case .failed, .owed: true
        }
    }

    func stopSessions(_ sessions: AnsweredSessions) async {
        await sessions.service.stop()
    }

    func stopSampler(_ sampler: SamplingProvider) async {
        await sampler.stopAndWait()
    }

    func closeStore(_ store: LiveStore) async -> Bool {
        history.close()
        let saved = await keepNoticed(in: store, by: store.persons)
        var checking = saved == 0 && store.state.withLock { $0.keptClear == false }
        if checking, await store.flows.isClearingOwed() {
            // The pipeline has already tried a final rebuild. Never loop on a failed one.
            if case .failed = await store.flows.compaction {
                checking = false
            } else {
                checking = await store.flows.finishClearing()
            }
        }
        await store.flows.finishCompactions()
        if checking, store.flows.givesFarEnds, store.flows.hold == nil, await !store.flows.isClearingOwed() {
            store.state.withLock { $0.keptClear = true }
        }
        return close(store.flows.database)
    }
}
