// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import Testing

/// Text against an observed name: which scalars are the same, where stars reach, and what a name that was cut can
/// still answer. Seeded names are held against a slow matcher that shares nothing with the package's.
@Suite(.timeLimit(.minutes(2)))
struct FilterTextMatcherTests {
    static func exact(_ value: String) -> FilterText {
        .exact(scalars(value))
    }

    static func folded(_ value: String) -> FilterText {
        .folded(scalars(value))
    }

    /// The pattern a bare value with stars is read as.
    static func pattern(_ value: String) -> FilterText {
        .pattern(value.unicodeScalars.split(separator: "*", omittingEmptySubsequences: false).map(Array.init))
    }

    static func whole(_ text: FilterText, _ name: ObservedString) -> FilterAnswer {
        FilterTextMatcher(text).matches(name)
    }

    static func within(_ text: FilterText, _ name: ObservedString) -> FilterAnswer {
        FilterTextMatcher(text).isFound(in: name)
    }

    @Test func `quoted text is the same scalars and nothing else`() {
        for (value, name, expected) in [
            ("Claude", "Claude", FilterAnswer.yes), ("Claude", "claude", .no), ("Claude", "Claude ", .no),
            ("Claude", "Claud", .no), ("a*b", "a*b", .yes), ("a*b", "axb", .no), ("\u{E9}", "\u{E9}", .yes),
            ("\u{E9}", "e\u{301}", .no), ("e\u{301}", "\u{E9}", .no), ("K", "\u{212A}", .no), ("\u{212A}", "K", .no),
            ("a\u{0}b", "a\u{0}b", .yes), ("a\u{200B}", "a", .no), ("x", "", .no),
        ] {
            #expect(Self.whole(Self.exact(value), ObservedString(name)) == expected, "\(scalars(value))")
        }
    }

    @Test func `bare text folds ASCII capitals on both sides and nothing else`() {
        for (value, name, expected) in [
            ("claude", "CLAUDE", FilterAnswer.yes), ("CLAUDE", "claude", .yes), ("a[z", "A[Z", .yes),
            ("@", "`", .no), ("[", "{", .no), ("\u{C9}", "\u{E9}", .no), ("k", "\u{212A}", .no),
            ("\u{E9}", "e\u{301}", .no), ("\u{130}", "i", .no), ("\u{FF21}", "\u{FF41}", .no), ("i", "\u{131}", .no),
            ("stra\u{DF}e", "STRASSE", .no),
        ] {
            #expect(Self.whole(Self.folded(value), ObservedString(name)) == expected, "\(scalars(value))")
            #expect(Self.within(Self.folded(value), ObservedString("x\(name)y")) == expected, "\(scalars(value))")
        }
    }

    @Test func `a star is any run of characters, none included`() {
        for (value, name, expected) in [
            ("a*", "a", FilterAnswer.yes), ("a*", "abc", .yes), ("a*", "ba", .no), ("*a", "a", .yes),
            ("*a", "cba", .yes), ("*a", "ab", .no), ("*a*", "xAx", .yes), ("*a*", "x", .no), ("a*a", "a", .no),
            ("a*a", "aa", .yes), ("ab*ba", "aba", .no), ("ab*ba", "abba", .yes), ("a**b", "ab", .yes),
            ("a*b*c", "a-b-c", .yes), ("a*b*c", "a-c-b", .no), ("a*bc*bc", "abcbc", .yes), ("a*bc*bc", "abc", .no),
            ("*ab*ab*", "abab", .yes), ("*ab*ab*", "aab", .no), ("*\u{E9}", "caf\u{E9}", .yes),
            ("*\u{E9}", "cafe\u{301}", .no), ("a*", "", .no), ("*aab*", "aaab", .yes), ("*abab*c", "ababac", .yes),
            ("*🙂*", "x🙂", .yes), ("🙂*🙂", "🙂", .no),
        ] {
            #expect(Self.whole(Self.pattern(value), ObservedString(name)) == expected, "\(value) \(name)")
        }
    }

    @Test func `plain text is found anywhere`() {
        for (value, name, expected) in [
            ("aab", "aaaab", FilterAnswer.yes), ("abab", "abaabab", .yes), ("abc", "ababab", .no), ("a", "", .no),
            ("node", "NODE 22", .yes), ("abcd", "abc", .no),
        ] {
            #expect(Self.within(Self.folded(value), ObservedString(name)) == expected, "\(value) \(name)")
        }
        #expect(Self.within(Self.exact("Node"), ObservedString("node Node")) == .yes)
        #expect(Self.within(Self.exact("Node"), ObservedString("node node")) == .no)
        // The parser never makes a pattern of plain text; if one came, its pieces would be found in order.
        #expect(Self.within(Self.pattern("a*b"), ObservedString("xxaxxbxx")) == .yes)
        #expect(Self.within(Self.pattern("a*b"), ObservedString("xxbxxaxx")) == .no)
    }

    /// The record holds only the first part of the name. Quoted text is never judged against it; for the rest, the
    /// answer is given only when no missing part could change it.
    @Test func `a name that was cut gives an answer only when the missing part cannot change it`() {
        for (value, kept, expected) in [
            // Bare text: the whole name is longer than what was kept, and starts with it.
            ("abc", "abc", FilterAnswer.notKnown), ("abc", "ab", .notKnown), ("ABC", "ab", .notKnown),
            ("abc", "", .notKnown), ("abc", "abcd", .no), ("abc", "x", .no), ("abc", "abx", .no),
        ] {
            #expect(Self.whole(Self.folded(value), cut(kept)) == expected, "\(value) \(kept)")
        }
        for (value, kept, expected) in [
            // A pattern whose last piece ends the name can never be judged past its first piece.
            ("a*c", "abc", FilterAnswer.notKnown), ("a*c", "xbc", .no), ("*c", "abc", .notKnown),
            ("*c", "", .notKnown), ("abc*d", "ab", .notKnown), ("abc*d", "ax", .no),
            // One that ends with a star is settled once every piece is found.
            ("a*", "abc", .yes), ("abc*", "ab", .notKnown), ("abc*", "xb", .no), ("*b*", "abc", .yes),
            ("*x*", "abc", .notKnown), ("a*c*", "abc", .yes), ("a*x*", "abc", .notKnown), ("b*x*", "abc", .no),
            ("*c*b*", "abc", .notKnown),
        ] {
            #expect(Self.whole(Self.pattern(value), cut(kept)) == expected, "\(value) \(kept)")
        }
        for (value, kept) in [("abc", "abc"), ("abc", "ab"), ("abc", "x"), ("abc", "abcd")] {
            #expect(Self.whole(Self.exact(value), cut(kept)) == .notKnown, "\(value) \(kept)")
        }
        #expect(Self.within(Self.folded("b"), cut("ABC")) == .yes)
        #expect(Self.within(Self.exact("b"), cut("ABC")) == .notKnown)
        #expect(Self.within(Self.folded("x"), cut("abc")) == .notKnown)
        // A name cut at the limit, as a provider cuts one.
        let long = ObservedString(String(repeating: "a", count: 5000))
        let kept = String(repeating: "a", count: 4096)
        #expect(Self.whole(Self.exact(kept), long) == .notKnown)
        #expect(Self.whole(Self.folded(kept), long) == .notKnown)
        #expect(Self.whole(Self.folded("a"), long) == .no)
        #expect(Self.whole(Self.pattern("a*"), long) == .yes)
        #expect(Self.whole(Self.pattern("a*a"), long) == .notKnown)
    }

    /// The same question asked of scalars, one at a time, with a table of every pair of positions.
    static func reference(_ pieces: [[Unicode.Scalar]], _ name: [Unicode.Scalar]) -> Bool {
        // A star is `nil`; `reached[i]` says whether the pattern so far can end after `i` scalars of the name.
        let pattern = pieces.map { $0.map(Optional.some) }.joined(separator: [nil])
        var reached = [true] + [Bool](repeating: false, count: name.count)
        for part in pattern {
            var next = [Bool](repeating: false, count: name.count + 1)
            for index in 0 ... name.count {
                if let part {
                    let fits = index > 0 && FilterScalars.asciiLowercased(part)
                        == FilterScalars.asciiLowercased(name[index - 1])
                    next[index] = fits && reached[index - 1]
                } else {
                    next[index] = reached[index] || (index > 0 && next[index - 1])
                }
            }
            reached = next
        }
        return reached[name.count]
    }

    /// Short names and patterns over few letters, so that pieces overlap, repeat and half fit.
    @Test func `seeded patterns match exactly the names a slow matcher says`() {
        var matched = 0
        let letters = ["a", "a", "a", "b", "b", "A", "\u{E9}", "🙂"]
        for seed in UInt64(0) ..< 40000 {
            var random = SeededGenerator(state: seed)
            func word(_ length: Int) -> String {
                (0 ..< random.below(length)).map { _ in random.pick(letters) }.joined()
            }
            var pieces = (0 ..< 1 + random.below(5)).map { _ in
                scalars(word(4))
            }
            if pieces.allSatisfy(\.isEmpty) {
                pieces[0] = ["a"]
            }
            // Half the names are the pieces with something between, so that they fit or nearly do.
            let near = pieces.map { text($0) }.joined(separator: random.chance(50) ? word(3) : "")
            let name = random.chance(50) ? word(12) : near
            let value = pieces.count == 1 ? FilterText.folded(pieces[0]) : .pattern(pieces)
            let expected = Self.reference(pieces, scalars(name))
            matched += expected ? 1 : 0
            #expect(Self.whole(value, ObservedString(name)) == FilterAnswer(expected), "seed \(seed)")
            let anywhere = Self.reference([[]] + pieces + [[]], scalars(name))
            #expect(Self.within(value, ObservedString(name)) == FilterAnswer(anywhere), "seed \(seed)")
            // Cut anywhere, the part that was kept never gives an answer the whole name does not.
            let kept = cut(text(scalars(name).dropLast(1 + random.below(3))))
            if !name.isEmpty {
                for (part, all) in [
                    (Self.whole(value, kept), expected), (Self.within(value, kept), anywhere),
                ] {
                    #expect(part == .notKnown || part == FilterAnswer(all), "seed \(seed)")
                }
            }
        }
        #expect(matched > 10000)
    }

    /// Every text of up to nine letters `a` and `b`, in names where it starts inside a first part of itself, so that a
    /// search has to know how much of it still fits after a letter that does not.
    @Test func `a text is found where it overlaps a part of itself`() {
        for length in 1 ... 9 {
            for bits in 0 ..< 1 << length {
                let piece = (0 ..< length).map { place -> Unicode.Scalar in bits >> place & 1 == 0 ? "a" : "b" }
                let matcher = FilterTextMatcher(.folded(piece))
                for start in 0 ..< length {
                    let name = piece[..<start] + piece
                    #expect(matcher.isFound(in: ObservedString(text(name))) == .yes, "\(text(piece)) after \(start)")
                    let short = Array(name.dropLast())
                    let isThere = short.indices.contains { short[$0...].starts(with: piece) }
                    let found = matcher.isFound(in: ObservedString(text(short)))
                    #expect(found == FilterAnswer(isThere), "\(text(piece)) after \(start), cut short")
                }
            }
        }
    }

    /// Names and values made to be slow: a search that starts again at each position would take billions of steps
    /// here, and the suite's time limit would end it. One that never goes back takes some millions.
    @Test func `the longest hostile names and values take work in line with their length`() {
        let name = ObservedString(String(repeating: "a", count: 4096))
        let half = [Unicode.Scalar](repeating: "a", count: 2047) + ["b"]
        let inside = FilterTextMatcher(.pattern([[], half, []]))
        let plain = FilterTextMatcher(.folded(half))
        let many = FilterTextMatcher(.pattern([[]] + [[Unicode.Scalar]](repeating: Array(half.suffix(240)), count: 16)))
        for _ in 0 ..< 1000 {
            #expect(inside.matches(name) == .no)
            #expect(plain.isFound(in: name) == .no)
            #expect(many.matches(name) == .no)
        }
    }
}
