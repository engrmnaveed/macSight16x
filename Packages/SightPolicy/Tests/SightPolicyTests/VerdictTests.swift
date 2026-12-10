// SPDX-License-Identifier: Apache-2.0

import SightPolicy
import Testing

@Suite("Verdicts")
struct VerdictTests {
    @Test func `rank runs from pass to stop`() {
        #expect(Verdict.allCases == [.pass, .note, .hold, .stop])
        #expect(Verdict.allCases.map(\.rank) == [0, 1, 2, 3])
    }

    @Test func `the stricter of two verdicts is the one of higher rank`() {
        for first in Verdict.allCases {
            for second in Verdict.allCases {
                let stricter = Verdict.stricter(first, second)
                #expect(stricter.rank == max(first.rank, second.rank))
                #expect(first.isStricter(than: second) == (first.rank > second.rank))
            }
        }
    }

    @Test func `verdicts and modes code as their names`() throws {
        #expect(Verdict.allCases.map(\.rawValue) == ["pass", "note", "hold", "stop"])
        #expect(Mode.allCases.map(\.rawValue) == ["watch", "guard", "lockdown"])
        #expect(try Coding.throughJSON(Verdict.allCases) == Verdict.allCases)
        #expect(try Coding.throughJSON(Mode.allCases) == Mode.allCases)
    }
}
