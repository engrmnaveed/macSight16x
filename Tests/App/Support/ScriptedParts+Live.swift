// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightStore
import Synchronization

/// What the wiring asks of the parts, each call written down and answered as the test says.
extension ScriptedParts: LiveParts {
    /// The place that a start gets, with the real locks where the test hands them in.
    struct Place: LivePlace {
        let mayRecord: Bool
        let locks: OpenCopy?
    }

    func elapsed() -> Duration {
        clock.now
    }

    func takePlace() async throws -> Place {
        let refusal = await ask(.takePlace)
        guard refusal != .error else { throw Failed() }
        let locks = try locks()
        return Place(mayRecord: refusal == nil && locks?.mayRecord != false, locks: locks)
    }

    func readLists(in _: Made, asking _: @Sendable () async -> DefaultBrowser?) async -> Made? {
        try? await make(.readLists)
    }

    func openStore(in _: Place) async throws -> Made {
        guard let made = try await make(.openStore, store) else { throw Failed() }
        return made
    }

    func startFlowTime(of _: Made, appStarted: Duration) async throws -> Made {
        state.withLock { $0.appStarted = appStarted }
        guard let made = try await make(.startFlowTime) else { throw Failed() }
        return made
    }

    func startSampler(after _: Made) async -> Made {
        _ = await ask(.startSampler)
        return Made(step: .startSampler)
    }

    func startSessions(_: Made, over _: Made) async -> Made {
        _ = await ask(.startSessions)
        return Made(step: .startSessions)
    }

    func save(_ reading: Made, in _: Made) async -> Made? {
        reading
    }

    func defaultBrowser() async -> DefaultBrowser {
        .notNamed
    }

    func differs(_: DefaultBrowser, in _: Made, refreshing _: Bool) -> Bool {
        false
    }

    func report(_: LiveStarted<ScriptedParts>) async -> LiveReport {
        LiveReport()
    }

    func unavailable() {}
    func noteOwnList(in _: Made) async {}
    func failedAttempt(in _: Made?) {}
    func stopChanges(in _: Made?) {}

    func prepareToQuit(_: Made, rebuilding _: Bool) async {}

    func startPipeline(_ from: PipelineParts<ScriptedParts>, changed _: @escaping @Sendable () -> Void) async -> Made {
        state.withLock {
            $0.madeFrom = [from.lists, from.store, from.time, from.sampler, from.sessions].map(\.step)
        }
        _ = await ask(.startPipeline)
        return Made(step: .startPipeline)
    }

    func readDays(by lists: Made, over _: Made) async {
        state.withLock { $0.daysReadBy.append(lists.number) }
        _ = await ask(.readDays)
    }

    func holdWriting(in _: Made?) {
        note(.holdWriting)
    }

    func goOnWriting(_: Made, by _: Made) async -> Bool {
        note(.goOnWriting)
        return true
    }

    func change(_: Made, _: Made, to lists: Made) async -> Bool {
        state.withLock { $0.changedTo.append(lists.number) }
        return await ask(.changeLists) == nil
    }

    func waitUntilOpen(_: Made, atMost limit: Duration) async -> Bool {
        state.withLock { $0.openingLimit = limit }
        return await ask(.waitUntilOpen) == nil
    }

    /// As the store's own loop: each minute's work beside the loop, and the loop's end waits for what is under way.
    func pullEachMinute(into _: Made, then work: @escaping @Sendable () async -> Void) async {
        let (minutes, minute) = AsyncStream<Int>.makeStream()
        state.withLock { $0.minutes = minute }
        await withTaskCancellationHandler {
            // Not before the other half is in place: a test that has seen this one may stop everything at once.
            note(.pullEachMinute)
            await withDiscardingTaskGroup { group in
                for await number in minutes {
                    group.addTask { [self] in
                        await work()
                        minuteEnded(number)
                    }
                }
            }
        } onCancel: {
            note(.endMinutes)
        }
    }

    func writeWhatWaits(_: Made, atMost limit: Duration) async -> Bool {
        state.withLock { $0.writingLimits.append(limit) }
        return await ask(.writeWhatWaits) == nil
    }

    func storeTime(of _: Made) -> Date? {
        state.withLock { $0.storeTime }
    }

    func runJobs(in _: Made, at time: Date) async {
        state.withLock { $0.jobsAt.append(time) }
        _ = await ask(.runJobs)
    }

    func retryCleanup(in _: Made) async {}

    /// The pipeline that opens nothing any more ends the wait for its opening, as the real one does. A rebuild is owed
    /// still where the test has this step refuse.
    func stopPipeline(_: Made, rebuilding: Bool) async -> Bool {
        state.withLock { $0.rebuilding.append(rebuilding) }
        let isOwed = await ask(.stopPipeline) != nil
        refuse(.waitUntilOpen, with: .none)
        letGo(.waitUntilOpen)
        return isOwed
    }

    func stopSessions(_: Made) async {
        _ = await ask(.stopSessions)
    }

    func stopSampler(_: Made) async {
        _ = await ask(.stopSampler)
    }

    func closeStore(_: Made) async -> Bool {
        await ask(.closeStore) == nil
    }

    func sleep(until moment: Duration) async throws {
        try await clock.sleep(until: moment)
    }
}
