// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import Testing

/// Figures made without a refusal: whatever they are made from, the fact agrees with its coverage, so nothing a page
/// counts can be a figure `Figure.init(_:coverage:)` would refuse.
struct FigureMakingTests {
    static let coverages: [Coverage] = [.exact, .sampled, .inferred, .unavailable]
    static let reasons: [UnknownReason?] = [nil, .notCovered, .notReported]

    @Test func `a figure made from a count agrees with its coverage, whatever it is made from`() {
        for weakest in Self.coverages {
            for missing in Self.reasons {
                for hasKnownPart in [true, false] {
                    let figure = Figure(counting: 3, hasKnownPart: hasKnownPart, missing: missing, weakest: weakest)
                    #expect(
                        figure.coverage.allows(figure.value),
                        "\(weakest), missing \(String(describing: missing)), known part \(hasKnownPart)"
                    )
                }
            }
        }
        for reason in [UnknownReason.notCovered, .notReported] {
            let figure = Figure<Int>(notKnown: reason)
            #expect(figure.coverage.allows(figure.value))
            #expect(figure.value == .unknown(reason))
        }
        let exact = Figure(exactly: 14)
        #expect(exact.coverage.allows(exact.value))
        #expect(exact.exact == 14)
    }

    @Test func `with every part known, a count is as good as its weakest part`() {
        #expect(Figure(counting: 3, weakest: .exact).exact == 3)
        for weakest in [Coverage.sampled, .inferred] {
            let figure = Figure(counting: 3, weakest: weakest)
            #expect(figure.value == .known(3))
            #expect(figure.coverage == weakest)
        }
        #expect(Figure(counting: 3, weakest: .unavailable).value == .unknown(.notCovered))
    }

    @Test func `with a part missing, a count is a lower bound, and never exact`() {
        for missing in [UnknownReason.notCovered, .notReported] {
            let figure = Figure(counting: 3, missing: missing, weakest: .exact)
            #expect(figure.value == .known(3))
            #expect(figure.coverage == .sampled)
            #expect(figure.exact == nil)
        }
        #expect(Figure(counting: 3, missing: .notReported, weakest: .inferred).coverage == .inferred)
    }

    @Test func `with no part known, a count is not known, and never a zero`() {
        for missing in [UnknownReason.notCovered, .notReported] {
            #expect(Figure(counting: 0, hasKnownPart: false, missing: missing, weakest: .exact)
                .value == .unknown(missing))
        }
    }

    @Test func `the weaker of two coverages, from either side`() {
        for (place, weak) in Self.coverages.enumerated() {
            for strong in Self.coverages.prefix(place + 1) {
                #expect(weak.weaker(strong) == weak)
                #expect(strong.weaker(weak) == weak)
            }
        }
    }
}
