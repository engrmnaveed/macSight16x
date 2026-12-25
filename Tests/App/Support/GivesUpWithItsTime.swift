// SPDX-License-Identifier: Apache-2.0

import Dispatch
import Synchronization
import Testing

/// For a suite over `ScriptedParts`: a test that has run out its time limit fails, and also ends.
///
/// The limit alone only cancels the test's task, and what hangs is mostly somewhere else: a step that is held, a sleep
/// on a clock that nobody moves any more, a task of the wiring's own. So all the parts that the test has made give up
/// then: whatever stands there goes on, and what comes later stands nowhere. Without that one failing test would hold
/// up the whole run, for as long as whoever runs it allows.
struct GivesUpWithItsTime: TestTrait, SuiteTrait, TestScoping {
    /// How long a test that has given up may still take. A fault that nothing here can end, as a wait of the wiring's
    /// own that nobody ends, takes the process with it after that, and the tests that are left run in another. Xcode
    /// ends such a process by itself half a minute after the limit, and then the log does not say which test it was.
    private static let grace = DispatchTimeInterval.seconds(15)

    /// The parts of the test that runs now.
    @TaskLocal static var made: PartsOfTest?

    let isRecursive = true

    func provideScope(
        for test: Test, testCase _: Test.Case?, performing function: @Sendable () async throws -> Void
    ) async throws {
        let made = PartsOfTest(), name = test.name
        defer { made.testEnded() }
        try await withTaskCancellationHandler {
            try await Self.$made.withValue(made) { try await function() }
        } onCancel: {
            made.giveUp()
            DispatchQueue.global().asyncAfter(deadline: .now() + Self.grace) {
                guard made.hasTestEnded else { fatalError("\(name) ran out its time, was given up, and did not end") }
            }
        }
    }
}

extension Trait where Self == GivesUpWithItsTime {
    /// A test that runs out its time limit also ends. Every suite over `ScriptedParts` has this beside its limit.
    static var givesUpWithItsTime: Self {
        GivesUpWithItsTime()
    }
}

/// The scripted parts that one test has made, which give up together.
final class PartsOfTest: Sendable {
    private struct State {
        var parts: [ScriptedParts] = []
        var isGivenUp = false
        var hasTestEnded = false
    }

    private let state = Mutex(State())

    var hasTestEnded: Bool {
        state.withLock { $0.hasTestEnded }
    }

    /// Takes in parts that the test has made.
    func add(_ parts: ScriptedParts) {
        let isGivenUp = state.withLock { state in
            state.parts.append(parts)
            return state.isGivenUp
        }
        if isGivenUp {
            parts.giveUp()
        }
    }

    fileprivate func giveUp() {
        let all = state.withLock { state in
            state.isGivenUp = true
            return state.parts
        }
        for parts in all {
            parts.giveUp()
        }
    }

    fileprivate func testEnded() {
        state.withLock { $0.hasTestEnded = true }
    }
}
