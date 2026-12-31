// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// The session service together with what the person said programs are (actors-and-agents §5): the one place that
/// changes either the answers or the registry file the service recognizes agents by.
///
/// - **At the start** the answers are read before the service begins, so that a program the person called an agent is
///   one from the first look, and nothing reads as a change of file.
/// - **A change** is kept first, and only then does the service use it. One that could not be kept changes nothing.
/// - **In turn.** Changes are made one at a time, in the order they were asked for, so that the service always ends
///   with the answer that was kept last. A change that was begun is finished, whether or not its caller still waits.
/// - **Not read.** While the answers could not be read, `current` is unknown, and the service uses what the person
///   said since. Each change tries to read them again, and so does `readAgain()`.
public actor AnsweredSessions {
    private enum Change {
        /// What the person says a program is, or `nil` to take back what they said.
        case answer(ProgramSignature, PersonsAnswer?)
        case readAgain
        case registry(AgentMatcher)
        case forgetEverything
    }

    /// The service. Its recognizer is changed through this type alone.
    public nonisolated let service: SessionService<ToldRecognizer>

    private let kept: any PersonsAnswers
    private var registry: AgentMatcher

    /// The answers the service uses: all of them once they were read, and before that the ones given since the start.
    private var used: [ProgramSignature: PersonsAnswer]
    private var areRead: Bool

    /// The latest change asked for, which the next one waits for.
    private var latest: Task<AnswerRefusal?, Never>?

    /// Reads the answers, then starts the service with a recognizer made from them and the registry.
    ///
    /// `starting` starts the service. It is called once, after the answers were read or could not be.
    public static func start(
        registry: AgentMatcher,
        answers kept: some PersonsAnswers,
        starting: (ToldRecognizer) async -> SessionService<ToldRecognizer>
    ) async -> AnsweredSessions {
        let read = try? await kept.answers()
        let service = await starting(ToldRecognizer(registry, answers: read ?? [:]))
        return AnsweredSessions(service: service, kept: kept, registry: registry, read: read)
    }

    private init(
        service: SessionService<ToldRecognizer>,
        kept: any PersonsAnswers,
        registry: AgentMatcher,
        read: [ProgramSignature: PersonsAnswer]?
    ) {
        self.service = service
        self.kept = kept
        self.registry = registry
        used = read ?? [:]
        areRead = read != nil
    }

    /// Everything the person said, by program; unknown while it could not be read.
    public var current: Observed<[ProgramSignature: PersonsAnswer]> {
        areRead ? .known(used) : .unknown(.notReported)
    }

    /// Keeps what the person said a program is, then has the service use it.
    public func keep(_ answer: PersonsAnswer, for program: ProgramSignature) async throws(AnswerRefusal) {
        try await inTurn(.answer(program, answer))
    }

    /// Forgets what the person said a program is, then has the service do without it.
    public func takeBack(_ program: ProgramSignature) async throws(AnswerRefusal) {
        try await inTurn(.answer(program, nil))
    }

    /// Reads the answers again, and has the service use them. If they cannot be read, nothing changes.
    public func readAgain() async throws(AnswerRefusal) {
        try await inTurn(.readAgain)
    }

    /// Changes the registry file the service recognizes agents by, and leaves the answers as they are.
    public func replaceRegistry(_ registry: AgentMatcher) async {
        // Nothing is read or written, so there is nothing to refuse.
        try? await inTurn(.registry(registry))
    }

    /// Forgets every session, process and answer in memory, as after the person deleted everything, and has the service
    /// begin again as if it were started now.
    ///
    /// Call it once the store has erased what it kept, and not if that failed: the answers are read again here, so that
    /// none that is gone from the store is used, and none given since is lost. If they cannot be read, none is used and
    /// `current` is unknown. It deletes nothing itself.
    public func forgetEverything() async {
        // Nothing is written, and an answer that cannot be read is no reason to go on with what was to be forgotten.
        try? await inTurn(.forgetEverything)
    }

    /// Delete the stored answers in the same order as changes. Nothing can be saved between the commit
    /// and the new recognizer, so it needs no read of the record.
    public func forgetEverything(after deleting: @escaping @Sendable () async throws -> Void) async throws {
        let before = latest
        let turn = Task {
            _ = await before?.value
            try await deleting()
            used = [:]
            areRead = true
            await service.forgetEverything(using: ToldRecognizer(registry, answers: [:]))
        }
        latest = Task {
            _ = await turn.result
            return nil
        }
        try await turn.value
    }

    // MARK: - One change at a time

    /// Makes a change once every change asked for before it is over, and says why it was refused, if it was.
    private func inTurn(_ change: Change) async throws(AnswerRefusal) {
        let before = latest
        // A task of its own: a caller that goes away, as a sheet that closes, does not leave a change half made.
        let turn = Task { () -> AnswerRefusal? in
            _ = await before?.value
            do throws(AnswerRefusal) {
                try await self.make(change)
                return nil
            } catch {
                return error
            }
        }
        latest = turn
        if let refusal = await turn.value {
            throw refusal
        }
    }

    /// Makes a change, and gives the service a recognizer made anew. Always, without asking whether it differs: the
    /// service finds that out.
    private func make(_ change: Change) async throws(AnswerRefusal) {
        switch change {
        case let .answer(program, answer):
            try await write(answer, for: program)
        case .readAgain:
            try await read()
        case let .registry(registry):
            self.registry = registry
        case .forgetEverything:
            used = [:]
            areRead = false
            try? await read()
            await service.forgetEverything(using: ToldRecognizer(registry, answers: used))
            return
        }
        await service.replaceRecognizer(ToldRecognizer(registry, answers: used))
    }

    private func write(_ answer: PersonsAnswer?, for program: ProgramSignature) async throws(AnswerRefusal) {
        if let answer {
            try await kept.keep(answer, for: program)
        } else {
            try await kept.takeBack(program)
        }
        used[program] = answer
        if !areRead {
            // The change is kept either way, so a read that fails here is no reason to say that it is not.
            try? await read()
        }
    }

    private func read() async throws(AnswerRefusal) {
        used = try await kept.answers()
        areRead = true
    }
}
