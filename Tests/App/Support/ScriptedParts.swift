// SPDX-License-Identifier: Apache-2.0

import Synchronization

/// Parts of a live start that make nothing and look at nothing: they write down what they are asked, in the order in
/// which they are asked it, and answer as the test says.
///
/// A step can be held, as one that takes minutes, and let go again. The place and the database can be real ones, over a
/// folder of the test's own (`init(place:store:)`).
final class ScriptedParts: LiveParts {
    /// What the parts are asked, each a call of `LiveParts`.
    enum Step: Hashable, CaseIterable, Sendable {
        case takePlace, readLists, openStore, startFlowTime, startSampler, startSessions, startPipeline, waitUntilOpen
        case stopPipeline, stopSessions, stopSampler, closeStore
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
        var holding: (any Sendable)?
    }

    struct Failed: Error {}

    /// A test that waits until a step was asked for so many times.
    private struct Waiter {
        let step: Step
        let times: Int
        let call: CheckedContinuation<Void, Never>
    }

    /// A wait that ends at a moment of the clock.
    private struct Sleeper {
        let until: Duration
        let call: CheckedContinuation<Bool, Never>
    }

    private struct State {
        var now = Duration.zero
        var sleepers: [Int: Sleeper] = [:]
        var sleepersMade = 0
        var waitingForSleepers: [CheckedContinuation<Void, Never>] = []
        var asked: [Step] = []
        var appStarted: Duration?
        var openingLimit: Duration?
        var madeFrom: [Step] = []
        var rebuilding: [Bool] = []
        var refusals: [Step: Refusal] = [:]
        var held: Set<Step> = []
        var standingAt: [Step: [CheckedContinuation<Void, Never>]] = [:]
        var waiting: [Waiter] = []
    }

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

    /// Moves the clock on, and ends each wait whose moment has come.
    func pass(_ time: Duration) {
        let due = state.withLock { state in
            state.now += time
            let due = state.sleepers.filter { $0.value.until <= state.now }
            for token in due.keys {
                state.sleepers[token] = nil
            }
            return due.values.map(\.call)
        }
        for call in due {
            call.resume(returning: true)
        }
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

    // MARK: What a test reads

    /// Everything that was asked, in its order.
    var asked: [Step] {
        state.withLock { $0.asked }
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

    /// How many wait for the clock now.
    var sleeping: Int {
        state.withLock { $0.sleepers.count }
    }

    /// Comes back once something waits for the clock.
    func somethingSleeps() async {
        await withCheckedContinuation { call in
            let isThere = state.withLock { state in
                guard state.sleepers.isEmpty else { return true }
                state.waitingForSleepers.append(call)
                return false
            }
            if isThere {
                call.resume()
            }
        }
    }

    /// Comes back once a step was asked for so many times.
    func reached(_ step: Step, times: Int = 1) async {
        await withCheckedContinuation { call in
            let isThere = state.withLock { state in
                guard state.asked.count(where: { $0 == step }) < times else { return true }
                state.waiting.append(Waiter(step: step, times: times, call: call))
                return false
            }
            if isThere {
                call.resume()
            }
        }
    }

    // MARK: How a step is asked

    /// Writes a step down, stands there while it is held, and says how it refuses, if it does.
    private func ask(_ step: Step) async -> Refusal? {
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
        await withCheckedContinuation { call in
            let isHeld = state.withLock { state in
                guard state.held.contains(step) else { return false }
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
        switch await ask(step) {
        case .none?: nil
        case .error?: throw Failed()
        case nil: try await value().map { Made(step: step, holding: $0) }
        }
    }

    // MARK: The parts

    func elapsed() -> Duration {
        state.withLock { $0.now }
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

    func waitUntilOpen(_: Made, atMost limit: Duration) async -> Bool {
        state.withLock { $0.openingLimit = limit }
        return await ask(.waitUntilOpen) == nil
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

    func closeStore(_: Made) async {
        _ = await ask(.closeStore)
    }

    func sleep(until moment: Duration) async throws {
        let token = state.withLock { state in
            state.sleepersMade += 1
            return state.sleepersMade
        }
        let hasCome = await withTaskCancellationHandler {
            await withCheckedContinuation { call in
                let (isOver, waiting) = state.withLock { state in
                    guard state.now < moment, !Task.isCancelled else {
                        return (true, [CheckedContinuation<Void, Never>]())
                    }
                    state.sleepers[token] = Sleeper(until: moment, call: call)
                    defer { state.waitingForSleepers = [] }
                    return (false, state.waitingForSleepers)
                }
                if isOver {
                    call.resume(returning: !Task.isCancelled)
                }
                for waiter in waiting {
                    waiter.resume()
                }
            }
        } onCancel: {
            state.withLock { $0.sleepers.removeValue(forKey: token) }?.call.resume(returning: false)
        }
        guard hasCome else { throw CancellationError() }
    }
}
