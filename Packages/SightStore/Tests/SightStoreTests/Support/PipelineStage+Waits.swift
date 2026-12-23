// SPDX-License-Identifier: Apache-2.0

@testable import SightFlows
import SightStore
import Synchronization

/// How a test waits for the pipeline and the store: for the thing itself, however long the machine takes for it. How
/// often a wait has looked does not say whether the store is still at work.
///
/// A wait is given up only when:
/// - A step of the store has failed. None may here, and the pipeline takes it again only when its clock moves.
/// - The ceiling is reached, which all the tests on the stage share: a fault that makes every one of them hang costs
///   the run nine minutes, and not nine for each.
/// - The test is stopped, as its own time limit does.
///
/// The test then fails, and says what it waited for, which step the store was at, and how many steps had failed.
extension PipelineStage {
    /// A wait that was given up, and all there is to say of it.
    struct GaveUp: Error, CustomStringConvertible {
        let description: String
    }

    /// Nine minutes after the first wait of them all began.
    private static let ceiling = ContinuousClock.now + .seconds(540)

    /// The databases of the tests that gave up. They are left open: closing one waits for what is under way in it, and
    /// that may be what hangs.
    private static let abandoned = Mutex<[FlowsDatabase]>([])

    /// Starts, and waits until the provider is read live.
    func start() async throws {
        try await finish("The provider is read") {
            await pipeline.start()
            try await Self.look { await pipeline.core.lanes[.contentFilter]?.phase == .live }
        }
    }

    /// Stops the pipeline.
    func stop() async throws -> FlowCompaction {
        try await finish("The pipeline stops") { await pipeline.stop() }
    }

    /// Has the pipeline erase the history by some work.
    func erase(by work: @escaping @Sendable () async throws -> Void) async throws {
        try await finish("The history is erased") { try await pipeline.erase(by: work) }
    }

    /// Waits until something is so, with no time passing.
    func reach(_ what: String, _ isSo: @escaping @Sendable () async throws -> Bool) async throws {
        try await finish(what) { try await Self.look(isSo) }
    }

    /// Waits until something is so, moving the clock on in tenths of a second, for some seconds of it at the most. It
    /// moves the clock only once the pipeline is at rest, so how long the pipeline and the store take changes nothing.
    func pass(
        _ seconds: Double,
        until what: String,
        _ isSo: @escaping @Sendable () async throws -> Bool
    ) async throws {
        try await finish(what) {
            for _ in 0 ..< Int(seconds * 10) {
                try await Self.look(isAtRest)
                if try await isSo() {
                    return
                }
                clock.advance(by: .milliseconds(100))
            }
            try await Self.look(isSo)
        }
    }

    private static func look(_ isSo: () async throws -> Bool) async throws {
        while try await !isSo() {
            try await Task.sleep(for: .milliseconds(1))
        }
    }

    /// What some work comes to. It is a task of its own, since what hangs may not answer when it is cancelled: a wait
    /// that is given up leaves it behind.
    private func finish<Value: Sendable>(
        _ what: String,
        _ work: @escaping @Sendable () async throws -> Value
    ) async throws -> Value {
        let outcome = Mutex<Result<Value, any Error>?>(nil)
        let task = Task {
            do {
                let value = try await work()
                outcome.withLock { $0 = .success(value) }
            } catch {
                outcome.withLock { $0 = .failure(error) }
            }
        }
        while true {
            if let result = outcome.withLock(\.self) {
                return try result.get()
            }
            if let why = whyGiveUp {
                task.cancel()
                Self.abandoned.withLock { $0.append(flows) }
                throw GaveUp(description: "\(what): \(why), at second \(now) of the pipeline's clock. \(watched.said)")
            }
            try? await Task.sleep(for: .milliseconds(1))
        }
    }

    private var whyGiveUp: String? {
        if watched.hasFailed {
            "given up since a step of the store failed"
        } else if ContinuousClock.now > Self.ceiling {
            "not so when the nine minutes of all these tests were over"
        } else if Task.isCancelled {
            "not so when the test was stopped"
        } else {
            nil
        }
    }
}
