// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import Testing

/// The rule for errors about how a term is put together (filter-language.md §7): a person who writes the term as the
/// hint says is not refused again for something in the same term. Each such error in seeded text is corrected here, by
/// steps of its own that share nothing with the parser's, and the text parsed again.
@Suite(.timeLimit(.minutes(2)))
struct FilterHintTests {
    /// Text with one term corrected.
    struct Correction {
        var scalars: [Unicode.Scalar]
        /// Where the corrected term starts, its key or its quotes.
        var start: Int

        /// Past the term's last character, and past the character right after it if that is not a separator or a
        /// parenthesis.
        var end: Int {
            var place = start
            while place < scalars.count, FilterScalars.isASCIILetter(scalars[place]) {
                place += 1
            }
            while place < scalars.count, ":<>=".unicodeScalars.contains(scalars[place]) {
                place += 1
            }
            if place < scalars.count, scalars[place] == "\"" {
                place += 1
                while place < scalars.count, scalars[place] != "\"" {
                    place += scalars[place] == "\\" ? 2 : 1
                }
                place += 1
            }
            while place < scalars.count, !" \t\n\r()".unicodeScalars.contains(scalars[place]) {
                place += 1
            }
            return place
        }
    }

    /// The text written as the hint for `error` says, or `nil` for an error with no such hint.
    static func corrected(_ input: [Unicode.Scalar], _ error: FilterError) -> Correction? {
        switch error.reason {
        case .dashForNot:
            let rest = input[(error.offset + 1)...]
            return Correction(scalars: input[..<error.offset] + scalars("not ") + rest, start: error.offset + 4)
        case let .looseComparison(key), let .equalsForColon(key):
            var start = error.offset
            if input[start] == ":" {
                start = input[..<start].lastIndex { FilterScalars.isASCIILetter($0) }! + 1 - key.rawValue.count
            }
            // The key, a colon, then the signs after it and what follows them, with no space on the way.
            var place = start + key.rawValue.count
            var signs: [Unicode.Scalar] = []
            while place < input.count, " \t\n\r<>=".unicodeScalars.contains(input[place])
                || input[place] == ":" && signs.isEmpty
            {
                if !FilterScalars.isSeparator(input[place]) {
                    signs.append(input[place])
                }
                place += 1
            }
            signs = signs.first == ":" ? Array(signs.dropFirst()) : Array(signs.drop { $0 == "=" })
            let key = input[..<(start + key.rawValue.count)]
            return Correction(scalars: key + [":"] + signs + input[place...], start: start)
        case let .unitApart(key):
            let range = error.offset ..< error.offset + error.length
            let joined = input[range].filter { !FilterScalars.isSeparator($0) }
            let colon = input[..<range.lowerBound].lastIndex(of: ":")!
            return Correction(
                scalars: input[..<range.lowerBound] + joined + input[range.upperBound...],
                start: colon - key.rawValue.count
            )
        default:
            return nil
        }
    }

    /// Corrects the error in `input`, if it is of these kinds, and checks that no error is left in the term. Gives
    /// whether there was one to correct.
    static func check(_ input: String, for subject: FilterSubject) -> Bool {
        guard let error = parseError(input, for: subject), var correction = corrected(scalars(input), error) else {
            return false
        }
        var left = parseError(text(correction.scalars), for: subject)
        // "No spaces" takes in the one before a unit.
        if let unit = left, case .unitApart = unit.reason, unit.offset < correction.end {
            correction = corrected(correction.scalars, unit)!
            left = parseError(text(correction.scalars), for: subject)
        }
        if let left {
            let isInTerm = left.offset < correction.end && left.offset + left.length > correction.start
            #expect(!isInTerm, "\(input.debugDescription), \(subject): \(error.reason), then \(left.reason)")
        }
        return true
    }

    @Test func `a term written as the hint says is not refused again`() {
        var corrected = 0
        for seed in FilterAcceptanceTests.seeds {
            for subject in FilterSubject.allCases {
                corrected += Self.check(FilterAcceptanceTests.input(seed: seed), for: subject) ? 1 : 0
            }
        }
        #expect(corrected > 1000)
        for seed in FilterRandomInputTests.seeds {
            for subject in FilterSubject.allCases {
                _ = Self.check(FilterRandomInputTests.input(seed: seed), for: subject)
            }
        }
    }

    /// The same for a dash before every such text: its own fault, or the fault of the term after it.
    @Test func `a term after a dash is not refused again once "not" is written`() {
        var corrected = 0
        for seed in FilterAcceptanceTests.seeds.prefix(20000) {
            for subject in FilterSubject.allCases {
                corrected += Self.check("-" + FilterAcceptanceTests.input(seed: seed), for: subject) ? 1 : 0
            }
        }
        #expect(corrected > 1000)
    }
}
