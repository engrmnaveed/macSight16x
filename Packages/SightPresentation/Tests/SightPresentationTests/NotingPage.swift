// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightPresentation

/// A page of who runs now that only notes what its reads tell it. A read gives the second it was asked for at, after
/// the sample day's now, and waits at a gate where a test gives one.
@MainActor
final class NotingPage: ActorsPage {
    /// A read, which prints as its words.
    typealias Read = String

    var hasSource = true
    var gate: Gate?

    /// What it was told, in order.
    private(set) var told: [String] = []

    func work(at moment: Date) -> (@Sendable () async -> String)? {
        guard hasSource else { return nil }
        let (words, gate) = ("read at \(Self.second(moment))", gate)
        return {
            await gate?.pass()
            return words
        }
    }

    func work(again read: String, at moment: Date) -> (@Sendable () async -> String)? {
        let words = "\(read), said at \(Self.second(moment))"
        return { words }
    }

    func load() {
        told.append("loads")
    }

    func finished(_ read: String) {
        told.append(read)
    }

    func wordedAgain(_ read: String) {
        told.append(read)
    }

    func gaveUp() {
        told.append("gave up")
    }

    private static func second(_ moment: Date) -> Int {
        Int(moment.timeIntervalSince(AgentsDay.now))
    }
}
