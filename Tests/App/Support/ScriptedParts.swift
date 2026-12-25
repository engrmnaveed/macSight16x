// SPDX-License-Identifier: Apache-2.0

import Foundation
import Synchronization

extension LiveWiring where Parts == ScriptedParts {
    /// The wiring over scripted parts, with their pages.
    init(parts: ScriptedParts) {
        self.init(parts: parts, pages: parts.pages)
    }
}

extension LiveStopped {
    /// Whether everything had ended within the limit, the database closed.
    var isInTime: Bool {
        self != .databaseStaysOpen && self != .outOfTime
    }
}

/// Parts of a live start that make nothing and look at nothing: they write down what they are asked, in the order in
/// which they are asked it, and answer as the test says.
///
/// A step can be held, as one that takes minutes, and let go again. The place and the database can be real ones, over a
/// folder of the test's own (`init(place:store:)`).
final class ScriptedParts: Sendable {
    /// What the parts are asked, each a call of `LiveParts`.
    enum Step: Hashable, CaseIterable, Sendable {
        case takePlace, readLists, openStore, startFlowTime, startSampler, startSessions, startPipeline, readDays
        case waitUntilOpen
        case stopPipeline, stopSessions, stopSampler, closeStore
        /// The pipeline and the sessions are given other lists.
        case changeLists
        /// The loop of the minutes begins; what a minute then asks for; and the pages are told of new data.
        case pullEachMinute, writeWhatWaits, runJobs, tellPages
        /// The loop of the minutes is told to end.
        case endMinutes
    }

    /// How a step answers that does not do what it is asked.
    enum Refusal: Sendable {
        /// It has nothing to give: `nil`, or no.
        case none
        /// It throws.
        case error
    }

    /// What a step gives: which one made it, with what it holds for a test that hands in real parts.
    struct Made: Sendable {
        let step: Step
        /// Which time the step was asked, from one: the lists of a second reading are others than the first's.
        var number = 1
        var holding: (any Sendable)?
    }

    struct Failed: Error {}

    /// A test that waits until a step was asked for so many times.
    private struct Waiter {
        let step: Step
        let times: Int
        let call: CheckedContinuation<Void, Never>
    }

    private struct State {
        var asked: [Step] = []
        var appStarted: Duration?
        var storeTime: Date?
        var jobsAt: [Date] = []
        var writingLimits: [Duration] = []
        var minutes: AsyncStream<CheckedContinuation<Void, Never>>.Continuation?
        var openingLimit: Duration?
        var changedTo: [Int] = []
        var daysReadBy: [Int] = []
        var madeFrom: [Step] = []
        var rebuilding: [Bool] = []
        var refusals: [Step: Refusal] = [:]
        var held: Set<Step> = []
        var standingAt: [Step: [CheckedContinuation<Void, Never>]] = [:]
        var waiting: [Waiter] = []
        var isGivenUp = false
    }

    /// The clock that the parts go by.
    let clock = ScriptedClock()

    private let state = Mutex(State())
    private let place: @Sendable () throws -> (any Sendable)?
    private let store: @Sendable () async throws -> any Sendable

    /// Makes parts that all answer yes. `place` and `store` are what the first and the third step do when they are
    /// asked, which is nothing for most tests.
    init(
        place: @escaping @Sendable () throws -> (any Sendable)? = { "place" },
        store: @escaping @Sendable () async throws -> any Sendable = { "store" }
    ) {
        self.place = place
        self.store = store
    }

    // MARK: What a test says

    /// Has a step refuse from now on.
    func refuse(_ step: Step, with refusal: Refusal) {
        state.withLock { $0.refusals[step] = refusal }
    }

    /// Has a step do again what it is asked.
    func accept(_ step: Step) {
        state.withLock { $0.refusals[step] = nil }
    }

    /// Has a step not come back from now on, until it is let go.
    func hold(_ step: Step) {
        state.withLock { _ = $0.held.insert(step) }
    }

    /// Lets a step go that was held, and each call of it that stands there.
    func letGo(_ step: Step) {
        let standing = state.withLock { state in
            state.held.remove(step)
            return state.standingAt.removeValue(forKey: step) ?? []
        }
        for call in standing {
            call.resume()
        }
    }

    /// Has the store know its time from now on, as some minutes after a start.
    func know(_ time: Date) {
        state.withLock { $0.storeTime = time }
    }

    /// One more pull is over, whatever came of it. Comes back once everything that a minute does after it is done.
    func minute() async {
        await reached(.pullEachMinute)
        let minutes = state.withLock { $0.minutes }
        await withTaskCancellationHandler {
            await withCheckedContinuation { done in
                guard case .enqueued? = minutes?.yield(done) else { return done.resume() }
            }
        } onCancel: {
            giveUp()
        }
    }

    /// A test over its time limit is cancelled. From then on nobody waits here for anything, so that it fails there
    /// and the others go on, where a step that never comes would hold up the whole run.
    private func giveUp() {
        let calls = state.withLock { state in
            state.isGivenUp = true
            defer { (state.waiting, state.standingAt) = ([], [:]) }
            return state.waiting.map(\.call) + state.standingAt.values.joined()
        }
        for call in calls {
            call.resume()
        }
    }

    // MARK: What a test reads

    /// Everything that was asked, in its order.
    var asked: [Step] {
        state.withLock { $0.asked }
    }

    /// What was asked until the loop of the minutes began, and since.
    var askedBeforeMinutes: [Step] {
        Array(asked.prefix { $0 != .pullEachMinute })
    }

    var askedInMinutes: [Step] {
        Array(asked.drop { $0 != .pullEachMinute }.dropFirst())
    }

    /// The times by the store at which the jobs were run.
    var jobsAt: [Date] {
        state.withLock { $0.jobsAt }
    }

    /// How long each writing of what waits was given.
    var writingLimits: [Duration] {
        state.withLock { $0.writingLimits }
    }

    /// The lists that the pipeline was changed to, each as which reading of them it was.
    var changedTo: [Int] {
        state.withLock { $0.changedTo }
    }

    /// The lists that the stored days were to be read by, the same way.
    var daysReadBy: [Int] {
        state.withLock { $0.daysReadBy }
    }

    /// The pages: that they are told is written down with what the parts are asked.
    var pages: LivePages {
        LivePages(dayHasNewData: { [self] in note(.tellPages) })
    }

    /// When the app started, as the store's time was told.
    var appStarted: Duration? {
        state.withLock { $0.appStarted }
    }

    /// How long the pipeline was given to open its runs.
    var openingLimit: Duration? {
        state.withLock { $0.openingLimit }
    }

    /// The steps that made what the pipeline was made from.
    var madeFrom: [Step] {
        state.withLock { $0.madeFrom }
    }

    /// For each time the pipeline was ended, whether it was to try the rebuild that is owed.
    var rebuilding: [Bool] {
        state.withLock { $0.rebuilding }
    }

    /// Comes back once a step was asked for so many times.
    func reached(_ step: Step, times: Int = 1) async {
        await withTaskCancellationHandler {
            await withCheckedContinuation { call in
                let isThere = state.withLock { state in
                    guard !state.isGivenUp, state.asked.count(where: { $0 == step }) < times else { return true }
                    state.waiting.append(Waiter(step: step, times: times, call: call))
                    return false
                }
                if isThere {
                    call.resume()
                }
            }
        } onCancel: {
            giveUp()
        }
    }

    // MARK: How a step is asked

    /// Writes a step down, and wakes who waits for it.
    private func note(_ step: Step) {
        let reached = state.withLock { state in
            state.asked.append(step)
            let count = state.asked.count { $0 == step }
            let reached = state.waiting.filter { $0.step == step && $0.times <= count }.map(\.call)
            state.waiting.removeAll { $0.step == step && $0.times <= count }
            return reached
        }
        for waiter in reached {
            waiter.resume()
        }
    }

    /// Writes a step down, stands there while it is held, and says how it refuses, if it does.
    private func ask(_ step: Step) async -> Refusal? {
        note(step)
        await withCheckedContinuation { call in
            let isHeld = state.withLock { state in
                guard !state.isGivenUp, state.held.contains(step) else { return false }
                state.standingAt[step, default: []].append(call)
                return true
            }
            if !isHeld {
                call.resume()
            }
        }
        return state.withLock { $0.refusals[step] }
    }

    /// The same for a step that has something to give, or throws.
    private func make(_ step: Step, _ value: () async throws -> (any Sendable)? = { "made" }) async throws -> Made? {
        let refusal = await ask(step)
        let number = state.withLock { $0.asked.count { $0 == step } }
        return switch refusal {
        case .none?: nil
        case .error?: throw Failed()
        case nil: try await value().map { Made(step: step, number: number, holding: $0) }
        }
    }
}

// MARK: - The parts

extension ScriptedParts: LiveParts {
    func elapsed() -> Duration {
        clock.now
    }

    func takePlace() async throws -> Made? {
        try await make(.takePlace, place)
    }

    func readLists() async -> Made? {
        try? await make(.readLists)
    }

    func openStore(in _: Made) async throws -> Made {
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

    func startPipeline(_ from: PipelineParts<ScriptedParts>) async -> Made {
        state.withLock {
            $0.madeFrom = [from.lists, from.store, from.time, from.sampler, from.sessions].map(\.step)
        }
        _ = await ask(.startPipeline)
        return Made(step: .startPipeline)
    }

    func readDays(by lists: Made) async {
        state.withLock { $0.daysReadBy.append(lists.number) }
        _ = await ask(.readDays)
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
        let (minutes, minute) = AsyncStream<CheckedContinuation<Void, Never>>.makeStream()
        state.withLock { $0.minutes = minute }
        await withTaskCancellationHandler {
            // Not before the other half is in place: a test that has seen this one may stop everything at once.
            note(.pullEachMinute)
            await withDiscardingTaskGroup { group in
                for await done in minutes {
                    group.addTask {
                        await work()
                        done.resume()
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
