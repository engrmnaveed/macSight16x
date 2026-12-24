// SPDX-License-Identifier: Apache-2.0

import Dispatch
import SightSampling
@testable import SightSamplingLive
import Synchronization
import Testing

/// How the live tests wait: for the thing itself, however long a busy Mac takes for it. Neither a number of looks nor a
/// set time says whether it still comes.
///
/// A wait is given up only when:
/// - The ceiling is reached, which all the live tests share: a fault that makes every one of them hang costs the run
///   nine minutes, and not nine for each.
/// - The test is stopped, as its own time limit does.
///
/// The test then ends there and fails, and says what it waited for and where the thing under test stood: in counts, and
/// in yes or no, never in a value read from this Mac. It asks nothing more of what may be what hangs.
enum LiveWait {
    /// A wait that was given up, and all there is to say of it.
    struct GaveUp: Error, CustomStringConvertible {
        let description: String

        init(_ what: String, _ why: String, _ standing: String) {
            description = "\(what): \(why). \(standing)"
        }
    }

    /// Nine minutes after the first wait of them all began: less than a test's own limit of ten.
    static let ceiling = ContinuousClock.now + .seconds(540)

    /// Why a wait ends though what it waits for has not come, if it does.
    static var whyGiveUp: String? {
        if ContinuousClock.now >= ceiling {
            "not so when the nine minutes of all the live tests were over"
        } else if Task.isCancelled {
            "not so when the test was stopped"
        } else {
            nil
        }
    }
}

/// Waits until something is so. `standing` says where the thing under test stands, should the wait be given up.
func eventually(_ what: String, standing: @autoclosure () -> String, _ isSo: () -> Bool) async throws {
    while !isSo() {
        if let why = LiveWait.whyGiveUp {
            let gaveUp = LiveWait.GaveUp(what, why, standing())
            if Task.isCancelled {
                // Once a test's own limit is over, the report leaves out an error it throws, but not an issue.
                Issue.record(gaveUp)
            }
            throw gaveUp
        }
        try? await Task.sleep(for: .milliseconds(5))
    }
}

/// Waits until something is so of a provider. It is asked in a task of its own, so that a provider that does not answer
/// does not keep the test from giving up.
func eventually(
    _ what: String,
    of provider: SamplingProvider,
    _ isSo: @escaping @Sendable (isolated SamplingProvider) -> Bool
) async throws {
    let answer = Mutex((isSo: false, standing: "The provider has not answered."))
    let asking = Task {
        while !Task.isCancelled {
            let standing = await provider.standing
            let isSo = await isSo(provider)
            answer.withLock { $0 = (isSo, standing) }
            if isSo {
                return
            }
            try? await Task.sleep(for: .milliseconds(5))
        }
    }
    defer { asking.cancel() }
    try await eventually(what, standing: answer.withLock(\.standing)) { answer.withLock(\.isSo) }
}

// MARK: - Where the thing under test stands

extension SamplingProvider {
    /// How far it is, in counts.
    var standing: String {
        "The provider's looks: \(looksCompleted), its rounds: \(forkWatchCounts.rounds), processes it watches: "
            + "\(forkWatchState.watched.count), processes running: \(state.runningProcesses.count), "
            + "connections open: \(state.openConnections.count)."
    }
}

extension ChildProcess {
    /// Waits until the process reader reads the child so, which says `what`.
    func waitUntilRead(_ what: String, _ isSo: (ProcessFacts) -> Bool) async throws {
        let reader = LiveProcessReader(personUserID: LiveProcessReader.currentUserID)
        var reading = "nothing yet"
        try await eventually(what, standing: "The reader says of the child: \(reading). \(standing)") {
            switch reader.readProcess(pid).facts {
            case let .success(facts):
                reading = "it can be read"
                return isSo(facts)
            case let .failure(failure):
                reading = failure.rawValue
                return false
            }
        }
    }
}

extension LiveForkWatch {
    /// How far it is, in counts.
    var standing: String {
        "Processes watched: \(watchedCount), events handled: \(eventsHandled)."
    }

    /// Waits until the watch has handled what it was handed so far.
    func waitUntilHandled() async throws {
        try await Self.waitForTurn(of: queue, standing: standing)
    }

    /// Waits until what was put on a watch's queue so far has run.
    static func waitForTurn(of queue: DispatchQueue, standing: @autoclosure () -> String) async throws {
        let hasRun = Mutex(false)
        queue.async {
            hasRun.withLock { $0 = true }
        }
        try await eventually("the watch's queue had its turn", standing: standing()) { hasRun.withLock(\.self) }
    }
}
