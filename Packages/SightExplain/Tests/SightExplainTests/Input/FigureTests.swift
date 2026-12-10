// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import Testing

/// A number in a summary, and how well the provider knew what it counts.
struct FigureTests {
    /// A fact, a coverage and whether they fit together (`Coverage.allows`).
    struct Case: Sendable, CustomTestStringConvertible {
        let fact: Observed<Int>
        let coverage: Coverage
        let fits: Bool

        var testDescription: String {
            "\(fact) under \(coverage)"
        }
    }

    static let cases: [Case] = [
        Case(fact: .known(14), coverage: .exact, fits: true),
        Case(fact: .known(14), coverage: .sampled, fits: true),
        Case(fact: .known(14), coverage: .inferred, fits: true),
        Case(fact: .known(14), coverage: .unavailable, fits: false),
        Case(fact: .unknown(.notReported), coverage: .exact, fits: true),
        Case(fact: .unknown(.notReported), coverage: .sampled, fits: true),
        Case(fact: .unknown(.notReported), coverage: .unavailable, fits: false),
        Case(fact: .unknown(.notCovered), coverage: .unavailable, fits: true),
        Case(fact: .unknown(.notCovered), coverage: .exact, fits: false),
        Case(fact: .unknown(.notCovered), coverage: .sampled, fits: false),
    ]

    @Test(arguments: cases)
    func `a figure is made only when its fact agrees with its coverage`(_ example: Case) {
        if example.fits {
            #expect(throws: Never.self) { try Figure(example.fact, coverage: example.coverage) }
        } else {
            #expect(throws: InputRefusal.factDisagreesWithCoverage) {
                try Figure(example.fact, coverage: example.coverage)
            }
        }
    }

    @Test(arguments: [UnknownReason.notCovered, .notReported])
    func `an unknown figure keeps its reason and is never a zero`(_ reason: UnknownReason) throws {
        let coverage: Coverage = reason == .notCovered ? .unavailable : .exact
        let figure = try Figure<Int>(.unknown(reason), coverage: coverage)
        #expect(figure.value.unknownReason == reason)
        #expect(figure.value != .known(0))
        #expect(figure.coverage == coverage)
    }

    @Test func `a known figure keeps its value and its coverage`() throws {
        let figure = try Figure<UInt64>(.known(3_400_000), coverage: .sampled)
        #expect(figure.value == .known(3_400_000))
        #expect(figure.coverage == .sampled)
    }
}
