// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import Testing

/// Text against an observed name: which scalars are the same, where stars reach, and what a name that was cut can
/// still answer. Seeded names are held against a slow matcher that shares nothing with the package's.
@Suite(.timeLimit(.minutes(2))) // limit: it only computes, so past this an input ran away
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

    /// Names and values made to be slow, at their longest: a long run of one letter, and a value that fits it almost to
    /// its end from every position.
    @Test func `the longest hostile names and values are answered`() {
        let name = ObservedString(String(repeating: "a", count: 4096))
        let half = [Unicode.Scalar](repeating: "a", count: 2047) + ["b"]
        #expect(Self.whole(.pattern([[], half, []]), name) == .no)
        #expect(Self.within(.folded(half), name) == .no)
        let many = [[Unicode.Scalar]](repeating: Array(half.suffix(240)), count: 16)
        #expect(Self.whole(.pattern([[]] + many), name) == .no)
        let ends = ObservedString(String(repeating: "a", count: 4095) + "b")
        #expect(Self.whole(.pattern([[], half]), ends) == .yes)
    }

    // MARK: Reads

    /// The places a search reads, in order, and what it found.
    static func reads(
        _ piece: FilterPiece,
        in text: [UInt8],
        from start: Int = 0,
        to limit: Int? = nil
    ) -> (places: [Int], end: Int?) {
        var places: [Int] = []
        let end = piece.end(from: start, to: limit ?? text.count) { place in
            places.append(place)
            return text[place]
        }
        return (places, end)
    }

    /// The bound on the work, counted and not timed. A search that starts again at each position reads these texts a
    /// thousand times over.
    @Test func `a search reads each byte of a name once, and never goes back`() {
        let run = [UInt8](repeating: UInt8(ascii: "a"), count: 4096)
        for count in [1, 2, 240, 2048, 4096] {
            let value = [Unicode.Scalar](repeating: "a", count: count - 1) + ["b"]
            let found = Self.reads(FilterPiece(value, folds: true), in: run)
            #expect(found.end == nil)
            #expect(found.places == Array(run.indices), "\(count)")
        }
        for seed in UInt64(0) ..< 5000 {
            var random = SeededGenerator(state: seed)
            let text = (0 ..< random.below(40)).map { _ in random.pick(Array("aaab".utf8)) }
            let value = (0 ..< 1 + random.below(6)).map { _ in random.pick(["a", "a", "b"] as [Unicode.Scalar]) }
            let start = random.below(text.count + 1)
            let limit = start + random.below(text.count - start + 1)
            let found = Self.reads(FilterPiece(value, folds: true), in: text, from: start, to: limit)
            // From where it starts to where the piece ends or the text does, and nothing beyond.
            #expect(found.places == Array(start ..< (found.end ?? limit)), "seed \(seed)")
        }
    }
}
