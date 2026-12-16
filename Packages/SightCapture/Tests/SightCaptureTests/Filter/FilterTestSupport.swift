// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import SightNet
import Testing

/// The scalars of a text, for comparing text values scalar by scalar.
func scalars(_ text: String) -> [Unicode.Scalar] {
    Array(text.unicodeScalars)
}

/// Text made of scalars.
func text(_ scalars: some Sequence<Unicode.Scalar>) -> String {
    String(String.UnicodeScalarView(scalars))
}

/// The filter a text parses to, for connections unless said otherwise.
func parsed(_ text: String, for subject: FilterSubject = .connections) throws(FilterError) -> Filter {
    try Filter(parsing: text, for: subject)
}

/// The error parsing a text gives, or `nil` if it parses.
func parseError(_ text: String, for subject: FilterSubject = .connections) -> FilterError? {
    do throws(FilterError) {
        _ = try Filter(parsing: text, for: subject)
        return nil
    } catch {
        return error
    }
}

/// The one term a text parses to, or `nil` if it parses to anything else.
func onlyTerm(_ text: String, for subject: FilterSubject = .connections) throws -> FilterTerm? {
    guard case let .term(term) = try parsed(text, for: subject).root else { return nil }
    return term
}

/// Whether an error's position lies within a text of `count` scalars and covers at least one of them.
func isWithin(_ error: FilterError, scalarCount count: Int) -> Bool {
    error.offset >= 0 && error.length >= 1 && error.offset + error.length <= count
}

/// Checks that text which parsed holds no hidden character raw, other than the separators tab, line feed and carriage
/// return: a property of the input, apart from anything the parser builds.
func expectNoRawHidden(_ input: String, _ comment: Comment? = nil, sourceLocation: SourceLocation = #_sourceLocation) {
    let raw = input.unicodeScalars.filter { FilterScalars.isHidden($0) && !FilterScalars.isSeparator($0) }
    #expect(raw.isEmpty, comment, sourceLocation: sourceLocation)
}

/// Checks the properties every parsed filter has: printing it and parsing the print gives the same filter, the print
/// is a fixed point, the print is within the text limit, and the print holds no hidden character raw.
func expectRoundTrip(_ filter: Filter, _ comment: Comment? = nil, sourceLocation: SourceLocation = #_sourceLocation) {
    let printed = filter.text
    #expect(printed.utf8.count <= FilterLimits.textBytes, comment, sourceLocation: sourceLocation)
    #expect(!printed.unicodeScalars.contains(where: FilterScalars.isHidden), comment, sourceLocation: sourceLocation)
    do throws(FilterError) {
        let again = try Filter(parsing: printed, for: filter.subject)
        #expect(again == filter, comment, sourceLocation: sourceLocation)
        #expect(scalars(again.text) == scalars(printed), comment, sourceLocation: sourceLocation)
    } catch {
        Issue.record("the print does not parse: \(error.reason) at \(error.offset)", sourceLocation: sourceLocation)
    }
}

extension SeededGenerator {
    /// One of the elements, which must not be empty.
    mutating func pick<Element>(_ elements: [Element]) -> Element {
        elements[below(elements.count)]
    }
}

/// Names that try every way a value could add syntax or hide something: quotes, backslashes, spaces, colons,
/// parentheses, stars, the keywords, controls, white space of every kind, direction marks and overrides, invisible
/// characters, emoji with joiners and selectors, canonically equivalent forms, the Kelvin sign, right-to-left letters.
enum HostileText {
    static let pieces: [String] = [
        "\"", "\\", " ", ":", "(", ")", "*", "and", "or", "not", "AND", "a", "Z", "-", ".", "_", "/", "'", "#",
        "<", ">", "=", "!", "&", "|", ",", "\\u{41}", "\\\"",
        "\u{0}", "\u{9}", "\u{A}", "\u{D}", "\u{1B}", "\u{7F}", "\u{80}", "\u{85}", "\u{9F}",
        "\u{A0}", "\u{2028}", "\u{2029}", "\u{3000}", "\u{1680}", "\u{2007}",
        "\u{200B}", "\u{200C}", "\u{200D}", "\u{200E}", "\u{200F}", "\u{202A}", "\u{202B}", "\u{202C}", "\u{202D}",
        "\u{202E}", "\u{2066}", "\u{2067}", "\u{2068}", "\u{2069}", "\u{061C}", "\u{FEFF}", "\u{2800}", "\u{AD}",
        "\u{E0041}", "\u{E007F}", "\u{FE0F}", "\u{FE00}", "\u{3164}", "\u{FFF9}", "\u{FFFE}", "\u{10FFFF}",
        "\u{E000}", "\u{F8FF}", "\u{FFFD}",
        "👨‍👩‍👧", "❤️", "🏳️‍🌈", "\u{E9}", "e\u{301}", "\u{212A}", "K", "\u{5D0}\u{5D1}", "\u{627}\u{644}",
        "Claude Code", "github.com", "GitHub.com.", "node 47102",
    ]

    /// A name of one to eight pieces.
    static func name(using random: inout SeededGenerator) -> String {
        (0 ..< 1 + random.below(8)).map { _ in random.pick(pieces) }.joined()
    }
}
