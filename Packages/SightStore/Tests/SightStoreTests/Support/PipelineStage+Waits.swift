// SPDX-License-Identifier: Apache-2.0

@testable import SightFlows
import SightStore
import Synchronization
import Testing

/// How a test waits for the pipeline and the store: for the thing itself, as every test here that waits (`Waits`).
///
/// Beside the ceiling, a wait here is given up at once when a step of the store has failed. None may in these tests,
/// and the pipeline takes it again only when its clock moves. The test then fails, and says what it waited for, which
/// step the store was at, and how many steps had failed.
extension PipelineStage {
    /// A wait that was given up, and all there is to say of it.
    struct GaveUp: Error, CustomStringConvertible {
        let description: String
    }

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

    /// Stops the pipeline, and has it clear the files of what was cleared unless told otherwise, so that a test can
    /// look for what is left in them.
    func stop(rebuilding: Bool = true) async throws -> FlowCompaction {
        try await finish("The pipeline stops") { await pipeline.stop(rebuilding: rebuilding) }
    }

    /// Changes the list of browsers, and nothing else.
    func change(to browsers: BrowserList) async throws {
        try await finish("The list is in use") { await pipeline.change(to: browsers, agents: .none) {} }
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
            let end = clock.now.offset + .seconds(seconds)
            while true {
                try await Self.look(isAtRest)
                if try await isSo() {
                    return
                }
                guard clock.now.offset < end else {
                    throw gaveUp(what, "not so after \(seconds) seconds of the clock, with the pipeline at rest")
                }
                clock.advance(by: .milliseconds(100))
            }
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
            if let why = watched.hasFailed ? "given up since a step of the store failed" : Waits.whyOver {
                task.cancel()
                Self.abandoned.withLock { $0.append(flows) }
                let gaveUp = gaveUp(what, why)
                if Task.isCancelled {
                    // Nothing says what a test throws once its own limit has stopped it.
                    Issue.record(gaveUp)
                }
                throw gaveUp
            }
            try? await Task.sleep(for: .milliseconds(1))
        }
    }

    private func gaveUp(_ what: String, _ why: String) -> GaveUp {
        GaveUp(description: "\(what): \(why), at second \(now) of the pipeline's clock. \(watched.said)")
    }
}
