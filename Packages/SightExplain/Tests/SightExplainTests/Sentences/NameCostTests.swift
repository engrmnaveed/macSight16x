// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// The lead's ruling G7 on M2-10: every pass over a name is linear in its length, so no name of the 4 KiB an observed
/// string holds costs a sentence more than a few milliseconds. The worst name the independent review found is one
/// character of 4 KiB of combining marks in descending combining class, which compatibility folding sorts: folding it
/// whole cost tens of milliseconds a sentence. The readable text now ends at the first character of more than
/// `SentenceName.maximumScalarsPerCharacter` scalars, where the cut already ended what is shown.
struct NameCostTests {
    /// Eight combining marks in descending combining class (240, 234, 233, 230, 220, 216, 202, 1).
    static let marks = "\u{345}\u{360}\u{35C}\u{301}\u{316}\u{31B}\u{327}\u{334}"

    /// `unit` repeated to at most `bytes` bytes of UTF-8.
    static func repeated(_ unit: String, bytes: Int) -> String {
        String(repeating: unit, count: max(bytes / unit.utf8.count, 1))
    }

    /// The review's worst names, of `bytes` bytes: one character of marks, and that character after a word, a bracket
    /// and a quotation mark, which other passes read.
    static func worst(bytes: Int) -> [String] {
        let cluster = "a" + repeated(marks, bytes: bytes - 1)
        return [cluster, "Held: x (\u{201C}" + cluster, repeated("\u{6F22}", bytes: bytes)]
    }

    /// The lowest of three runs of `body`.
    static func lowest(_ body: () -> Void) -> Duration {
        let clock = ContinuousClock()
        return (0 ..< 3).map { _ in clock.measure(body) }.min() ?? .zero
    }

    /// Every line a name stands in as an actor, an agent, a tool and a scope's owner, at every depth.
    static func lines(_ name: String) throws -> [Burst] {
        let github = try Destinations.github()
        let drop = try Destinations.drop()
        let bot = try Subjects.bot(name)
        let left = try Subjects.agent(name, rootRunning: .known(false))
        return try [
            Bursts.make(subject: bot, destination: github, bytes: .unknown(.notReported), tools: ["npx"]),
            Bursts.make(subject: left, destination: drop, line: Bursts.hold(.addedToScope), tools: ["curl"]),
            Bursts.make(subject: Subjects.bot("OpenClaw"), destination: github, tools: [name]),
            Bursts.make(subject: Subjects.observed(name), destination: drop, line: Bursts.hold(.addedToScope)),
        ]
    }

    @Test func `the worst name the review found costs a sentence a few milliseconds at most, at every depth`() throws {
        for name in Self.worst(bytes: ObservedString.byteLimit) {
            #expect(!ObservedString(name).isTruncated || name.utf8.count > ObservedString.byteLimit)
            for burst in try Self.lines(name) {
                for depth in Depth.allCases {
                    let took = Self.lowest { _ = Words.text(burst, depth) }
                    #expect(took < .milliseconds(10), "\(depth) took \(took)")
                }
            }
            let took = Self.lowest { _ = Names.observed(name) }
            #expect(took < .milliseconds(10), "making the name took \(took)")
        }
    }
}
