// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightStore
import Synchronization
import Testing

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
/// A step can be held, as one that takes minutes, and let go again. The locks of the copies that are open and the
/// database can be real ones, over a folder of the test's own (`init(locks:store:)`).
final class ScriptedParts: Sendable {
    /// What the parts are asked, each a call of `LiveParts`.
    enum Step: Hashable, CaseIterable, Sendable {
        case takePlace, readLists, openStore, startFlowTime, startSampler, startSessions, startPipeline, readDays
        case waitUntilOpen
        case stopPipeline, stopSessions, stopSampler, closeStore
        /// The pipeline and the sessions are given other lists, and may write nothing of what connects until they are.
        case changeLists, holdWriting, goOnWriting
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

    /// What a step gives: which one made it, with what it holds for a test that hands in a real database.
    struct Made: Sendable {
        let step: Step
        /// Which time the step was asked, from one: the lists of a second reading are others than the first's.
        var number = 1
        var holding: (any Sendable)?
    }

    struct Failed: Error {}

    /// A test that waits until a step was asked for so many times.
    fileprivate struct Waiter {
        let step: Step
        let times: Int
        let call: CheckedContinuation<Void, Never>
    }

    struct State {
        var asked: [Step] = []
        var appStarted: Duration?
        var storeTime: Date?
        var jobsAt: [Date] = []
        var writingLimits: [Duration] = []
        /// Begins a minute, each with its number.
        var minutes: AsyncStream<Int>.Continuation?
        var openingLimit: Duration?
        var changedTo: [Int] = []
        var daysReadBy: [Int] = []
        var toldOfHold: [LiveHold?] = []
        var madeFrom: [Step] = []
        var rebuilding: [Bool] = []
        fileprivate var refusals: [Step: Refusal] = [:]
        fileprivate var held: Set<Step> = []
        /// The calls of a step that stand there, each by what lets it go on.
        fileprivate var standingAt: [Step: [@Sendable () -> Void]] = [:]
        fileprivate var waiting: [Waiter] = []
        fileprivate var minutesBegun = 0
        fileprivate var minutesUnderWay: [Int: CheckedContinuation<Void, Never>] = [:]
        fileprivate var isGivenUp = false
    }

    /// The clock that the parts go by.
    let clock = ScriptedClock()
    /// What holds the pages while they are told.
    let pageHold = ThreadHold()

    /// What was asked, and what the test says. For the parts themselves: a test reads what is below.
    let state = Mutex(State())
    let locks: @Sendable () throws -> OpenCopy?
    let store: @Sendable () async throws -> any Sendable

    /// Makes parts that all answer yes. `locks` and `store` are what a start gets as its place and its database when it
    /// asks, which is nothing real for most tests.
    init(
        locks: @escaping @Sendable () throws -> OpenCopy? = { nil },
        store: @escaping @Sendable () async throws -> any Sendable = { "store" }
    ) {
        self.locks = locks
        self.store = store
        guard let ofTest = GivesUpWithItsTime.made else {
            Issue.record("a suite over scripted parts has the trait `.givesUpWithItsTime`, or it can hang the run")
            return
        }
        ofTest.add(self)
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

    /// Has the calls of a step that come from now on come back again. Those that stand there still do not.
    func holdNoMore(_ step: Step) {
        state.withLock { _ = $0.held.remove(step) }
    }

    /// Lets a step go that was held, and each call of it that stands there.
    func letGo(_ step: Step) {
        let standing = state.withLock { state in
            state.held.remove(step)
            return state.standingAt.removeValue(forKey: step) ?? []
        }
        for goOn in standing {
            goOn()
        }
    }

    /// Has the store know its time from now on, as some minutes after a start.
    func know(_ time: Date) {
        state.withLock { $0.storeTime = time }
    }

    /// One more pull is over, whatever came of it. Comes back once everything that a minute does after it is done.
    func minute() async {
        await reached(.pullEachMinute)
        await withCheckedContinuation { call in
            let isBegun = state.withLock { state in
                state.minutesBegun += 1
                guard !state.isGivenUp, case .enqueued? = state.minutes?.yield(state.minutesBegun) else { return false }
                state.minutesUnderWay[state.minutesBegun] = call
                return true
            }
            if !isBegun {
                call.resume()
            }
        }
    }

    /// The test has run out its time (`GivesUpWithItsTime`). From then on nobody waits here for anything.
    func giveUp() {
        let (calls, standing) = state.withLock { state in
            state.isGivenUp = true
            defer { (state.waiting, state.standingAt, state.minutesUnderWay) = ([], [:], [:]) }
            return (state.waiting.map(\.call) + state.minutesUnderWay.values, state.standingAt.values.flatMap(\.self))
        }
        for call in calls {
            call.resume()
        }
        for goOn in standing {
            goOn()
        }
        clock.giveUp()
        pageHold.letGo()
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

    /// The pages: that they are told is written down with what the parts are asked. While they are held they keep the
    /// main actor, as pages that hang do.
    var pages: LivePages {
        LivePages(dayHasNewData: { [self] hold in
            state.withLock { $0.toldOfHold.append(hold) }
            note(.tellPages)
            pageHold.pass()
        })
    }

    /// Each time the pages were told, why nothing of what connects was being stored.
    var toldOfHold: [LiveHold?] {
        state.withLock { $0.toldOfHold }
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
    }

    // MARK: How a step is asked

    /// Everything that a minute does is done, so whoever asked for it goes on.
    func minuteEnded(_ number: Int) {
        state.withLock { $0.minutesUnderWay.removeValue(forKey: number) }?.resume()
    }

    /// Writes a step down, and wakes who waits for it.
    func note(_ step: Step) {
        for waiter in state.withLock({ $0.note(step).reached }) {
            waiter.resume()
        }
    }

    /// Writes a step down, stands there while it is held, and says how it refuses, if it does.
    func ask(_ step: Step) async -> Refusal? {
        _ = await stand(at: step)
        return state.withLock { $0.refusals[step] }
    }

    /// The same for a step that has something to give, or throws.
    func make(_ step: Step, _ value: () async throws -> any Sendable = { "made" }) async throws -> Made? {
        let number = await stand(at: step)
        return switch state.withLock({ $0.refusals[step] }) {
        case .none?: nil
        case .error?: throw Failed()
        case nil: try await Made(step: step, number: number, holding: value())
        }
    }

    /// Writes a step down, stands there while it is held, and says which time it was asked. The first two are one act:
    /// a test that has seen the step asked for finds it standing there.
    private func stand(at step: Step) async -> Int {
        await withCheckedContinuation { (call: CheckedContinuation<Int, Never>) in
            let (number, reached, isHeld) = state.withLock { state in
                let (number, reached) = state.note(step)
                let isHeld = !state.isGivenUp && state.held.contains(step)
                if isHeld {
                    state.standingAt[step, default: []].append { call.resume(returning: number) }
                }
                return (number, reached, isHeld)
            }
            for waiter in reached {
                waiter.resume()
            }
            if !isHeld {
                call.resume(returning: number)
            }
        }
    }
}

private extension ScriptedParts.State {
    /// Writes a step down. Gives which time it was asked, and who has waited for that.
    mutating func note(_ step: ScriptedParts.Step) -> (number: Int, reached: [CheckedContinuation<Void, Never>]) {
        asked.append(step)
        let number = asked.count { $0 == step }
        let reached = waiting.filter { $0.step == step && $0.times <= number }.map(\.call)
        waiting.removeAll { $0.step == step && $0.times <= number }
        return (number, reached)
    }
}
