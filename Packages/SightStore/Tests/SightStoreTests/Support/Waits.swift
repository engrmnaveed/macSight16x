// SPDX-License-Identifier: Apache-2.0

import Testing

/// How the tests here wait for what other tasks do: for the thing itself, however long the machine takes for it. How
/// often a wait has looked says how busy the machine is, and not whether what it waits for is still being worked on.
///
/// A wait is given up when the ceiling is reached, which all of them share: a fault that makes many tests hang costs
/// the run twenty-four minutes, and not as much for each. The test goes on after it. With a clock that it moves by
/// hand, every later wait may then look for what can no longer come: read a test's first issue, since the later ones
/// may only follow from it.
///
/// A test that waits has a limit of twenty-five minutes too. That cancels the test, so it does not end a call that
/// does not answer a cancel.
///
/// Both are that long because of how the tests run. Nearly all of them begin at once and take turns on as many threads
/// as the machine has cores, so one that has little to do can be over only when the whole package is. On GitHub's three
/// cores that has taken 465 seconds, and both leave it three times as long.
enum Waits {
    /// Twenty-four minutes after the first wait of them all first looked in vain.
    static let ceiling = ContinuousClock.now + .seconds(1440)

    /// Why a wait goes on no longer. `nil` while it does.
    static var whyOver: String? {
        if ContinuousClock.now > ceiling {
            "not so when the twenty-four minutes that all waits share were over"
        } else if Task.isCancelled {
            "not so when the test was stopped"
        } else {
            nil
        }
    }
}

/// Waits until something is so. Returns whether it is: if not, the wait was given up, and an issue says why.
func eventually(
    sourceLocation: SourceLocation = #_sourceLocation,
    _ isSo: () async throws -> Bool
) async rethrows -> Bool {
    while try await !isSo() {
        if let why = Waits.whyOver {
            Issue.record("A wait was given up: \(why)", sourceLocation: sourceLocation)
            return false
        }
        try? await Task.sleep(for: .milliseconds(1))
    }
    return true
}
