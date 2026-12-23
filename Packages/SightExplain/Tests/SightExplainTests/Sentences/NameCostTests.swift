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
/// whole cost tens of milliseconds a sentence. The readable text now ends at the first stack of marks, where the cut
/// already ended what is shown, so no character it holds has more than `SentenceName.maximumScalarsPerCharacter`
/// scalars.
///
/// The test reads growth, not the clock (ruling G12). A busy machine slows a 1 KiB name and a 4 KiB name alike, so the
/// second's time against the first's says whether the passes are linear, where a bound in milliseconds said how busy
/// the machine was. Linear passes measured about 3.6 times; the passes before G7 measured 12.5 times. The time is the
/// thread's processor time: with the packages tested side by side (M0-23), the hosted runner's wall clock read a linear
/// pass at 9 to 14 times.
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

    /// The processor time this thread spends running `body`. On a busy machine a pass also waits for a processor, the
    /// longer pass more often, and waiting is not the pass's cost.
    static func processorTime(_ body: () -> Void) -> Duration {
        let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        body()
        return .nanoseconds(Int64(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start))
    }

    /// The lowest of five runs of `short` and of `long`, taken in turn, so that a busy spell slows both.
    static func lowest(_ short: () -> Void, _ long: () -> Void) -> Growth {
        let runs = (0 ..< 5).map { _ in (short: processorTime(short), long: processorTime(long)) }
        return Growth(short: runs.map(\.short).min() ?? .zero, long: runs.map(\.long).min() ?? .zero)
    }

    /// What a name of 1 KiB and the same name of 4 KiB cost.
    struct Growth {
        let short: Duration
        let long: Duration

        /// Whether four times the name costs what a linear pass would: under eight times the shorter name's time and a
        /// millisecond, which covers what does not grow with the name, and under a ceiling no linear pass comes near.
        var isLinear: Bool {
            long < short * 8 + .milliseconds(1) && long < .milliseconds(100)
        }
    }

    /// The growth from `short` to `long`. A pair that looks slow is measured up to four more times, and each name keeps
    /// the lowest time it has had: a busy machine can stall any measure, a longer one more often (the packages' tests
    /// run side by side, M0-23), while a pass that is not linear is slow every time.
    static func growth(from short: () -> Void, to long: () -> Void) -> Growth {
        var growth = lowest(short, long)
        for _ in 0 ..< 4 where !growth.isLinear {
            let again = lowest(short, long)
            growth = Growth(short: min(growth.short, again.short), long: min(growth.long, again.long))
        }
        return growth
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

    @Test func `four times the worst name costs a sentence what a linear pass would, at every depth`() throws {
        let quarter = Self.worst(bytes: ObservedString.byteLimit / 4)
        let whole = Self.worst(bytes: ObservedString.byteLimit)
        for (short, long) in zip(quarter, whole) {
            #expect(!ObservedString(long).isTruncated || long.utf8.count > ObservedString.byteLimit)
            for (few, many) in try zip(Self.lines(short), Self.lines(long)) {
                for depth in Depth.allCases {
                    let growth = Self.growth(from: { _ = Words.text(few, depth) }, to: { _ = Words.text(many, depth) })
                    #expect(growth.isLinear, "\(depth): \(growth.short) for 1 KiB, \(growth.long) for 4 KiB")
                }
            }
            let growth = Self.growth(from: { _ = Names.observed(short) }, to: { _ = Names.observed(long) })
            #expect(growth.isLinear, "making the name: \(growth.short) for 1 KiB, \(growth.long) for 4 KiB")
        }
    }
}
