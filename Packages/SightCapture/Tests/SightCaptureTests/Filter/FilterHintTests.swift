// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import Testing

/// The rule for errors about how a term is put together (filter-language.md §7): a person who writes the term as the
/// hint says is not refused again for something in the same term. Each such error is corrected here, by steps of its
/// own that share nothing with the parser's, and the text parsed again. The whole term counts, a dash before it too.
/// The rule has one exception, a dash before a term that is also written apart, and it is counted apart.
@Suite(.timeLimit(.minutes(2))) // limit: it only computes, so past this an input ran away
struct FilterHintTests {
    /// Text with one term corrected.
    struct Correction {
        var scalars: [Unicode.Scalar]
        /// Where the corrected term starts, its key or its quotes.
        var start: Int

        /// Where the word that holds the term's key starts: at the key, or before it, at a dash.
        var wordStart: Int {
            var place = start
            while place > 0, !" \t\n\r()\"".unicodeScalars.contains(scalars[place - 1]) {
                place -= 1
            }
            return place
        }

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
                place = quotesEnd(from: place, in: scalars)
            }
            while place < scalars.count, !" \t\n\r()".unicodeScalars.contains(scalars[place]) {
                place += 1
            }
            return place
        }

        /// The error the text still has, if it is in this term.
        func errorLeft(for subject: FilterSubject) -> FilterError? {
            guard let error = parseError(text(scalars), for: subject),
                  error.offset < end, error.offset + error.length > wordStart
            else { return nil }
            return error
        }
    }

    /// Past the quote that closes the one at `start`.
    static func quotesEnd(from start: Int, in scalars: [Unicode.Scalar]) -> Int {
        var place = start + 1
        while place < scalars.count, scalars[place] != "\"" {
            place += scalars[place] == "\\" ? 2 : 1
        }
        return place + 1
    }

    /// The text written as the hint for `error` says, or `nil` for an error with no such hint.
    static func corrected(_ input: [Unicode.Scalar], _ error: FilterError) -> Correction? {
        let range = error.offset ..< error.offset + error.length
        switch error.reason {
        case .dashForNot:
            return Correction(
                scalars: input[..<range.lowerBound] + scalars("not ") + input[range.upperBound...],
                start: range.lowerBound + 4
            )
        case let .looseComparison(key) where range.count == 1:
            // "Write the colon right after the key", and nothing else.
            let keyEnd = input[..<range.lowerBound].lastIndex { FilterScalars.isASCIILetter($0) }! + 1
            return Correction(
                scalars: Array(input[..<keyEnd]) + input[range.lowerBound...],
                start: keyEnd - key.rawValue.count
            )
        case .looseComparison where !"<>=".unicodeScalars.contains(input[range.upperBound - 1]):
            // "Write" the whole term marked, "with no spaces": those inside quotes stay.
            var term: [Unicode.Scalar] = []
            var place = range.lowerBound
            while place < range.upperBound {
                let next = input[place] == "\"" ? quotesEnd(from: place, in: input) : place + 1
                if !FilterScalars.isSeparator(input[place]) {
                    term += input[place ..< next]
                }
                place = next
            }
            #expect(place == range.upperBound)
            return Correction(
                scalars: input[..<range.lowerBound] + term + input[range.upperBound...],
                start: range.lowerBound
            )
        case let .looseComparison(key), let .equalsForColon(key):
            return tightened(input, key, at: range.lowerBound)
        case let .unitApart(key):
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

    /// The key at `start`, a colon, then the signs after it and what follows them, with no space on the way.
    static func tightened(_ input: [Unicode.Scalar], _ key: FilterKey, at start: Int) -> Correction {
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
    }

    /// How many terms were corrected, and how many of them had a dash left to correct.
    struct Tally {
        var corrected = 0
        var dashes = 0
    }

    /// Corrects the error in `input`, if it is of these kinds, and checks that no error is left in the term.
    static func check(_ input: String, for subject: FilterSubject, _ tally: inout Tally) {
        guard let error = parseError(input, for: subject), var correction = corrected(scalars(input), error) else {
            return
        }
        tally.corrected += 1
        var left = correction.errorLeft(for: subject)
        // "No spaces" after a comparison or a colon for `=` takes in the one before a unit, which is not marked.
        if let unit = left, case .unitApart = unit.reason, isMarkedToItsComparison(error, in: scalars(input)) {
            correction = corrected(correction.scalars, unit)!
            left = correction.errorLeft(for: subject)
        }
        // The exception: the parts first, then the dash, and nothing after it.
        if let dash = left, dash.reason == .dashForNot, error.reason != .dashForNot {
            tally.dashes += 1
            correction = corrected(correction.scalars, dash)!
            left = correction.errorLeft(for: subject)
        }
        if let left {
            Issue.record("\(input.debugDescription), \(subject): \(error.reason), then \(left.reason)")
        }
    }

    static func isMarkedToItsComparison(_ error: FilterError, in input: [Unicode.Scalar]) -> Bool {
        switch error.reason {
        case .looseComparison, .equalsForColon: "<>=".unicodeScalars.contains(input[error.offset + error.length - 1])
        default: false
        }
    }

    static func check(_ inputs: some Sequence<String>) -> Tally {
        var tally = Tally()
        for input in inputs {
            for subject in FilterSubject.allCases {
                check(input, for: subject, &tally)
            }
        }
        return tally
    }

    @Test(arguments: FilterAcceptanceTests.records)
    func `a term of any key written as the hint says is not refused again`(_ record: FilterAcceptanceTests.Record) {
        let terms = FilterAcceptanceTests.terms(record)
        let tally = Self.check(terms)
        #expect(tally.corrected > 50)
        #expect(tally.dashes == 0)
        let dashed = Self.check(terms.map { "-" + $0 })
        #expect(dashed.corrected > 50)
        #expect(dashed.dashes > 50)
    }

    @Test func `a term written as the hint says is not refused again`() {
        let tally = Self.check(FilterAcceptanceTests.seeds.lazy.map(FilterAcceptanceTests.input))
        #expect(tally.corrected > 1000)
        _ = Self.check(FilterRandomInputTests.seeds.lazy.map(FilterRandomInputTests.input))
    }

    /// The same for a dash before every such text: its own fault, or the fault of the term after it.
    @Test func `a term after a dash is refused again only for the dash`() {
        let inputs = FilterAcceptanceTests.seeds.prefix(20000).lazy.map { "-" + FilterAcceptanceTests.input(seed: $0) }
        let tally = Self.check(inputs)
        #expect(tally.corrected > 1000)
        #expect(tally.dashes > 100)
    }

    /// "To search for it as a word, write and before it" is said of a size with no decimals, where it is true. A
    /// duration needs its unit, and a part of a byte is no size.
    @Test func `writing "and" before a unit works where the hint offers it`() {
        for key in [FilterKey.sent, .received, .bytes, .length] {
            let subject: FilterSubject = key == .length ? .packets : .connections
            for number in ["0", "5", "443", "18446744"] {
                for unit in ["B", "KB", "mb", "GB", "TB"] {
                    let start = "\(key.rawValue):>\(number)"
                    #expect(parseError("\(start) \(unit)", for: subject)?.reason == .unitApart(key))
                    #expect(parseError("\(start) and \(unit)", for: subject) == nil)
                }
            }
        }
        #expect(parseError("sent:1.5 KB")?.reason == .unitApart(.sent))
        #expect(parseError("sent:1.5 and KB")?.reason == .badValue(.sent))
        #expect(parseError("duration:5 s")?.reason == .unitApart(.duration))
        #expect(parseError("duration:5 and s")?.reason == .missingUnit)
    }
}
