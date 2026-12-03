// SPDX-License-Identifier: Apache-2.0

import SightCore
import Testing

/// `Coverage` and `UnknownReason` live in SightCore. Their tests sit here with the seam's other tests
/// until SightCore's rewrite (M0-07) has landed.
struct CoverageTests {
    @Test func `coverage has four levels with stable names`() {
        #expect(Coverage.allCases.map(\.rawValue) == ["exact", "sampled", "inferred", "none"])
    }

    @Test func `there are two reasons a fact can be unknown, with stable names`() {
        #expect(UnknownReason.allCases.map(\.rawValue) == ["notCovered", "notReported"])
    }

    @Test(arguments: Coverage.allCases)
    func `coverage survives coding unchanged`(coverage: Coverage) throws {
        #expect(try Coding.throughJSON(coverage) == coverage)
        #expect(try Coding.throughPropertyList(coverage) == coverage)
    }

    @Test(arguments: Coverage.allCases)
    func `a value agrees with any coverage but none`(coverage: Coverage) {
        #expect(coverage.allows(Observed.known(1)) == (coverage != .none))
    }

    @Test(arguments: Coverage.allCases)
    func `not covered is the reason exactly when there is no coverage`(coverage: Coverage) {
        #expect(coverage.allows(Observed<Int>.unknown(.notCovered)) == (coverage == .none))
        #expect(coverage.allows(Observed<Int>.unknown(.notReported)) == (coverage != .none))
    }

    @Test func `a level this version does not know does not decode`() {
        #expect(throws: DecodingError.self) {
            try Coding.decode(Coverage.self, fromJSON: "\"complete\"")
        }
    }
}
