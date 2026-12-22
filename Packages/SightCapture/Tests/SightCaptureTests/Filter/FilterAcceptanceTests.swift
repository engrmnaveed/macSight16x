// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import Testing

/// Which text is a filter and which is refused, held to a record. A change to the errors, their positions or their
/// hints must leave it alone; only a change to the language itself may change it, and then the record is taken again.
@Suite(.timeLimit(.minutes(2)))
struct FilterAcceptanceTests {
    /// The parts of a term in the order they are written, each with the choices for it, some of them wrong and some
    /// nothing at all: key, space, colon, space, relation, space, value, space, unit or word. All ASCII, so no Unicode
    /// table changes the record. Kept apart from the lists other tests share: a change here changes the record though
    /// the language is the same.
    static let parts: [[String]] = [
        ["sent", "bytes", "port", "length", "duration", "tls", "host", "actor", "actor", "verdict", "lenght", "x", ""],
        Array(repeating: "", count: 9) + [" "],
        Array(repeating: ":", count: 12) + ["=", "::", ""],
        Array(repeating: "", count: 10) + [" ", "\t"],
        ["", "", "", "", "", "", ">", "<", ">=", "<=", "=", ">>"],
        Array(repeating: "", count: 9) + [" "],
        ["1", "5", "443", "9", "1.5", "1.25", "1.3", "1KB", "5s", "held", "\"x\"", "x", "a*"]
            + ["...", ".", "1.", ".5", "1.2345", "1.2.3", "*", ""],
        ["", "", "", "", " ", " \n"],
        ["", "", "", "", "KB", "mb", "B", "ms", "s", "min", "x", "and", ".", ")"],
    ]

    /// What stands between two terms.
    static let joins = [" ", " ", " and ", " or ", " not ", "\n", " (", ") ", ""]

    static let seeds: Range<UInt64> = 0 ..< 40000

    /// One term or two.
    static func input(seed: UInt64) -> String {
        var random = SeededGenerator(state: seed)
        var input = random.pick(["", "", "", "(", "not "])
        for index in 0 ... random.below(2) {
            if index > 0 {
                input += random.pick(joins)
            }
            for choices in parts {
                input += random.pick(choices)
            }
        }
        return input
    }

    @Test func `the same text is accepted and the same text refused`() {
        var accepted: [FilterSubject: Int] = [:]
        // FNV-1a over one byte for each answer, in order.
        var digest: UInt64 = 0xCBF2_9CE4_8422_2325
        for seed in Self.seeds {
            let input = Self.input(seed: seed)
            for subject in FilterSubject.allCases {
                let isAccepted = parseError(input, for: subject) == nil
                accepted[subject, default: 0] += isAccepted ? 1 : 0
                digest = (digest ^ (isAccepted ? 1 : 0)) &* 0x100_0000_01B3
            }
        }
        #expect(accepted[.connections] == 1516)
        #expect(accepted[.packets] == 1379)
        #expect(digest == 0x1D3F_4566_198C_B7F2)
    }
}
