// SPDX-License-Identifier: Apache-2.0

import Synchronization
import Testing

/// For a suite that holds a store or a session engine back (`DayStore.hold()`, `MadeEngine.hold()`): a test that has
/// run out its time limit fails, and also ends.
///
/// The limit alone only cancels the test's task. A read that a test holds back is mostly a task of its own, which hears
/// nothing of that. Nor may its wait end where the test drops the read itself: a store that does not answer is what the
/// test is about. So once the time is over, whatever the test holds is let go, and nothing that comes after is held.
/// Each read has its answer then, and gives its turn on.
struct LetsGoWithItsTime: TestTrait, SuiteTrait, TestScoping {
    /// What the test that runs now holds back.
    @TaskLocal static var holds: Holds?

    let isRecursive = true

    func provideScope(
        for _: Test, testCase _: Test.Case?, performing function: @Sendable () async throws -> Void
    ) async throws {
        let holds = Holds()
        try await withTaskCancellationHandler {
            try await Self.$holds.withValue(holds) { try await function() }
        } onCancel: {
            holds.letGo()
        }
    }
}

extension Trait where Self == LetsGoWithItsTime {
    /// A test that runs out its time limit also ends. Every suite that holds something back has this beside its limit.
    static var letsGoWithItsTime: Self {
        LetsGoWithItsTime()
    }
}

/// What one test holds back, each with the way to let it go.
final class Holds: Sendable {
    private struct State {
        var isOver = false
        var releases: [@Sendable () async -> Void] = []
    }

    private let state = Mutex(State())

    /// Whether something may be held back now, which `release` then lets go of once the test's time is over. Not where
    /// it is over already, nor in a suite that has not the trait.
    static func begin(_ release: @escaping @Sendable () async -> Void) -> Bool {
        guard let holds = LetsGoWithItsTime.holds else {
            Issue.record("a suite that holds something back needs .letsGoWithItsTime")
            return false
        }
        return holds.state.withLock { state in
            guard !state.isOver else { return false }
            state.releases.append(release)
            return true
        }
    }

    fileprivate func letGo() {
        let releases = state.withLock { state in
            state.isOver = true
            return state.releases
        }
        for release in releases {
            Task { await release() }
        }
    }
}
