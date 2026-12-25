// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightSampling
import Testing

/// A made-up Mac whose programs are asked who signed them look by look, as the provider does: each look passes in what
/// the checks found, and the checks it plans run, one at a time, before the next look.
struct AskedMac {
    /// What the check of a process's program comes to.
    enum Answer {
        case signed
        case failed(ReadFailure)
        /// It never comes to anything, and no check behind it is made.
        case neverReturns
    }

    var driver: CoreDriver
    var book = SigningBook()
    /// What runs now.
    var processes: [ProcessFacts]
    /// The answers that are no signature.
    var answers: [ProcessKey: Answer] = [:]
    /// Whether the list of processes a look reads is whole.
    var isListWhole = true
    private(set) var looks = 0
    private(set) var isStuck = false
    /// The budget each look gave.
    private(set) var budgets: [SigningBudget] = []

    /// A Mac on which `count` processes run, looked at once a second if someone watches, else every five.
    init(running count: Int, isWatched: Bool = true, limit: Int = ProviderStream.openRecordLimit) {
        driver = CoreDriver(limit: limit)
        processes = (0 ..< count).map { Fixture.facts(Self.key($0), program: "tool-\($0)") }
        if isWatched {
            driver.core.setProcessAttention(Attention(isWatched: true, focus: []), at: .zero)
        }
    }

    /// The key of the process at `index` of those that run at the start.
    static func key(_ index: Int) -> ProcessKey {
        Fixture.key(Int32(100 + index))
    }

    var isOver: Bool {
        driver.core.firstPass.isOver
    }

    /// How many of the processes the stream holds as running have a signature.
    var signed: Int {
        driver.core.state.runningProcesses.count { $0.signing.isKnown }
    }

    /// The process at `index` runs another program from now on.
    mutating func runAnother(_ index: Int, _ program: String) {
        processes[index] = Fixture.facts(processes[index].key, program: program)
    }

    /// The next look when it is due, then the checks it planned. With `fails`, its list could not be read.
    @discardableResult
    mutating func look(fails: Bool = false) -> LookCompletion? {
        guard let due = driver.core.nextDue() else { return nil }
        let list = fails ? .failure(.notSupported) : Fixture.list(processes, complete: isListWhole)
        let completion = driver.look(
            at: due / .seconds(1), list, of: processes, signing: SigningResults(book)
        )
        looks += 1
        guard let completion else { return nil }
        book.forget(completion.released)
        budgets.append(completion.signingBudget)
        // As the provider: a look that wants nothing checked plans nothing.
        guard !completion.signingRequests.isEmpty else { return completion }
        for request in book.plan(completion.signingRequests, budget: completion.signingBudget).checks where !isStuck {
            switch answers[request.key] ?? .signed {
            case .signed:
                book.record(request, .success(SignatureReading(
                    identity: Fixture.signing("p\(request.key.pid)"), path: request.path
                )))
            case let .failed(failure):
                book.record(request, .failure(failure))
            case .neverReturns:
                isStuck = true
            }
        }
        return completion
    }

    /// Looks until the first pass is over, and gives the number of the look that ended it, or `nil` if none of `most`
    /// did.
    mutating func lookThatEndsIt(most: Int = 100) -> Int? {
        while !isOver, looks < most {
            look()
        }
        return isOver ? looks : nil
    }
}
