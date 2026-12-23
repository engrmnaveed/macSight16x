// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore

/// Answers in memory that refuse, or keep a caller waiting, when the test says so, and that note what was asked.
final class ScriptedAnswers: PersonsAnswers, Sendable {
    enum Call: Hashable {
        case read
        case keep(PersonsAnswer, ProgramSignature)
        case takeBack(ProgramSignature)
    }

    private struct State {
        var calls: [Call] = []
        var refusals: [Call: AnswerRefusal] = [:]
        var held: Set<Call> = []
        var cancelled: [Call] = []
    }

    private let state = WatchedState(State())
    let memory: AnswersInMemory

    init(_ kept: [ProgramSignature: PersonsAnswer] = [:]) {
        memory = AnswersInMemory(kept)
    }

    func answers() async throws(AnswerRefusal) -> [ProgramSignature: PersonsAnswer] {
        try note(.read)
        let read = try await memory.answers()
        await returnFrom(.read)
        return read
    }

    func keep(_ answer: PersonsAnswer, for program: ProgramSignature) async throws(AnswerRefusal) {
        try note(.keep(answer, program))
        try await memory.keep(answer, for: program)
        await returnFrom(.keep(answer, program))
    }

    func takeBack(_ program: ProgramSignature) async throws(AnswerRefusal) {
        try note(.takeBack(program))
        try await memory.takeBack(program)
        await returnFrom(.takeBack(program))
    }

    private func note(_ call: Call) throws(AnswerRefusal) {
        let refusal = state.update { state in
            state.calls.append(call)
            return state.refusals[call]
        }
        if let refusal {
            throw refusal
        }
    }

    /// Keeps the caller of a held call, whose work is done by then, until it is let go.
    private func returnFrom(_ call: Call) async {
        await state.wait { !$0.held.contains(call) }
        if Task.isCancelled {
            state.update { $0.cancelled.append(call) }
        }
    }

    /// Everything asked, in order.
    var calls: [Call] {
        state.now.calls
    }

    /// The calls that were told to stop before they returned.
    var cancelled: [Call] {
        state.now.cancelled
    }

    /// Refuses a call from now on, or stops refusing it.
    func refuse(_ call: Call, with refusal: AnswerRefusal?) {
        state.update { $0.refusals[call] = refusal }
    }

    /// Keeps whoever makes this call waiting once it is done, until `letGo(_:)`.
    func hold(_ call: Call) {
        state.update { $0.held.insert(call) }
    }

    func letGo(_ call: Call) {
        state.update { $0.held.remove(call) }
    }

    /// Waits until a call was made.
    func waitFor(_ call: Call) async {
        await state.wait { $0.calls.contains(call) }
    }
}

/// Keeps the session service at one piece of work, so that nothing else reaches it, until the test lets it go.
///
/// The work runs on a thread of its own: an actor runs a task's work where the task prefers it to. So no thread that
/// other tests need is held.
final class BusyService: TaskExecutor, Sendable {
    private let queue = DispatchQueue(label: "BusyService")
    private let isBusy = WatchedState(false)
    private let mayEnd = DispatchSemaphore(value: 0)

    func enqueue(_ job: consuming ExecutorJob) {
        let job = UnownedJob(job)
        queue.async { job.runSynchronously(on: self.asUnownedTaskExecutor()) }
    }

    /// Returns once the service is busy. Whoever calls it calls `end()` too, whatever happens in between.
    func begin(on service: SessionService<ToldRecognizer>) async {
        Task(executorPreference: self) {
            await service.stay {
                self.isBusy.update { $0 = true }
                self.mayEnd.wait()
            }
        }
        await isBusy.wait(until: \.self)
    }

    func end() {
        mayEnd.signal()
    }
}

private extension SessionService {
    /// Does something on the service that takes as long as it takes.
    func stay(_ work: () -> Void) {
        work()
    }
}

/// The session service with the person's answers beside it, over a provider and a clock the test drives.
struct AnsweredHarness {
    let provider = ScriptedProcessProvider()
    let clock = ManualClock()
    let kept: ScriptedAnswers
    let sessions: AnsweredSessions
    var world = EngineWorld()
    private var sent = 0

    init(_ kept: ScriptedAnswers = ScriptedAnswers(), registry: AgentMatcher = ToldFixture.matcher(.nothing)) async {
        self.kept = kept
        sessions = await Self.start(kept, registry, provider, clock)
        await provider.waitForSubscriptions(1)
    }

    static func start(
        _ kept: ScriptedAnswers,
        _ registry: AgentMatcher,
        _ provider: ScriptedProcessProvider,
        _ clock: ManualClock
    ) async -> AnsweredSessions {
        await AnsweredSessions.start(registry: registry, answers: kept) { recognizer in
            await SessionService.start(
                provider: provider,
                recognizer: recognizer,
                began: EngineWorld.began,
                home: ProjectFixture.rule,
                projectIDs: CountingProjectIDs(),
                clock: clock,
                timing: SessionServiceTests.timing
            )
        }
    }

    /// Sends what the world did since the last send, and lets the stream go quiet, so that the service settles it.
    mutating func settle(_ extra: [ProcessEvent] = []) async {
        let service = sessions.service
        let events = Array(world.events[sent...]) + extra
        sent = world.events.count
        let before = await service.eventsTaken
        provider.send(events)
        await service.waitUntilTaken(before + events.count)
        await quiet()
    }

    /// Lets the stream go quiet with nothing sent.
    func quiet() async {
        let service = sessions.service
        await provider.waitUntilAsked()
        guard await service.waitsForQuiet else { return }
        let settled = await service.quietSettles
        await clock.waitForSleepers(1)
        clock.advance(by: SessionServiceTests.timing.quietAfter)
        await service.waitUntilQuietSettles(settled + 1)
    }

    /// The answers the service's recognizer has.
    var used: [ProgramSignature: PersonsAnswer] {
        get async { await sessions.service.state.engine.recognizer.answers }
    }

    /// The session of the program with this process, if there is one.
    func session(_ root: ProcessKey) async -> AgentSession? {
        await sessions.service.snapshot().sessions.first { $0.root.process == root }
    }
}
