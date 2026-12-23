// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import SightNet
import Testing

/// "Copy as filter": from any observed name, filter text that parses to one term whose value is that name, scalar by
/// scalar, so that it matches exactly that name. The text is always quoted and shows every hidden character as an
/// escape, so a name can never add syntax or display in an order other than its own.
@Suite(.timeLimit(.minutes(3))) // limit: it only computes, so past this an input ran away
struct FilterCopyTests {
    static let seeds: Range<UInt64> = 0 ..< 5000

    /// The term a copied value must parse to.
    static func expected(_ key: FilterCopyKey, _ value: [Unicode.Scalar]) -> FilterTerm {
        switch key {
        case .actor: .actor(.exact(value))
        case .process: .process(.exact(value))
        case .session: .session(.exact(value))
        case .rule: .rule(.exact(value))
        case .host: .host(.quoted(value))
        }
    }

    /// Checks one name copied with every key.
    static func expectCopies(_ name: String, sourceLocation: SourceLocation = #_sourceLocation) {
        for key in FilterCopyKey.allCases {
            do {
                let copied = try Filter.copiedText(key, ObservedString(name))
                #expect(copied.hasPrefix(key.rawValue + ":\""), sourceLocation: sourceLocation)
                #expect(copied.hasSuffix("\""), sourceLocation: sourceLocation)
                #expect(
                    !copied.unicodeScalars.contains(where: FilterScalars.isHidden),
                    "a hidden character is copied raw",
                    sourceLocation: sourceLocation
                )
                let filter = try Filter(parsing: copied, for: .connections)
                #expect(filter.root == .term(expected(key, scalars(name))), sourceLocation: sourceLocation)
                #expect(scalars(filter.text) == scalars(copied), sourceLocation: sourceLocation)
                if key != .rule {
                    let packets = try Filter(parsing: copied, for: .packets)
                    #expect(packets.root == .term(expected(key, scalars(name))), sourceLocation: sourceLocation)
                }
            } catch {
                Issue.record("\(key) did not copy: \(error)", sourceLocation: sourceLocation)
            }
        }
    }

    @Test func `every hostile name copies to a term of exactly that name`() {
        for seed in Self.seeds {
            var random = SeededGenerator(state: seed)
            Self.expectCopies(HostileText.name(using: &random))
        }
    }

    @Test(arguments: HostileText.pieces + [
        "and", "or", "not", "*", "\"", "\\", "\\\"", "a\"b\\c", ":", "a:b", "(a)", "a b", " ", "  lead", "trail  ",
        "host:evil", "\") or (\"", "\\u{41}", "exe.\u{202E}txt.exe", "\u{202B}abc\u{202C}", "e\u{301}", "\u{212A}",
        "\u{1}\u{2}\u{1F}\u{7F}\u{9F}", "a\u{0}b",
    ])
    func `each hostile piece copies to a term of exactly that piece`(_ name: String) {
        Self.expectCopies(name)
    }

    @Test func `the longest names copy, with every character escaped, within the text limit`() throws {
        // Controls are one byte each and the longest to write: "\u{1F}" is six.
        let controls = String(repeating: "\u{1F}", count: 4096)
        let zeroWidth = String(repeating: "\u{200B}", count: 1365) + "a"
        let plain = String(repeating: "a", count: 4096)
        let quotes = String(repeating: "\"", count: 4096)
        for name in [controls, zeroWidth, plain, quotes] {
            #expect(name.utf8.count == 4096)
            let copied = try Filter.copiedText(.process, ObservedString(name))
            #expect(copied.utf8.count <= FilterLimits.textBytes)
            #expect(try Filter(parsing: copied, for: .connections).root == .term(.process(.exact(scalars(name)))))
        }
    }

    @Test func `a name that is canonically equivalent or differs in case copies to a different term`() throws {
        let precomposed = try Filter.copiedText(.actor, ObservedString("caf\u{E9}"))
        let decomposed = try Filter.copiedText(.actor, ObservedString("cafe\u{301}"))
        // As `String`s the two texts are equal, since `String` equality is canonical equivalence; their scalars
        // differ, and so do the filters.
        #expect(precomposed == decomposed)
        #expect(scalars(precomposed) != scalars(decomposed))
        #expect(try parsed(precomposed) != parsed(decomposed))
        let kelvin = try Filter.copiedText(.actor, ObservedString("\u{212A}"))
        let letter = try Filter.copiedText(.actor, ObservedString("K"))
        #expect(try parsed(kelvin) != parsed(letter))
        let capital = try Filter.copiedText(.actor, ObservedString("Claude"))
        let lower = try Filter.copiedText(.actor, ObservedString("claude"))
        #expect(try parsed(capital) != parsed(lower))
    }

    @Test func `the copied text escapes exactly what it must`() throws {
        #expect(try Filter.copiedText(.actor, ObservedString("Claude Code")) == "actor:\"Claude Code\"")
        #expect(try Filter.copiedText(.host, ObservedString("github.com")) == "host:\"github.com\"")
        #expect(try Filter.copiedText(.process, ObservedString("a\"b\\c")) == "process:\"a\\\"b\\\\c\"")
        #expect(try Filter.copiedText(.process, ObservedString("exe.\u{202E}txt")) == "process:\"exe.\\u{202E}txt\"")
        #expect(try Filter.copiedText(.session, ObservedString("\u{0}\t\n")) == "session:\"\\u{0}\\u{9}\\u{A}\"")
        #expect(try Filter.copiedText(.rule, ObservedString("❤️")) == "rule:\"❤\\u{FE0F}\"")
        #expect(try Filter.copiedText(.actor, ObservedString("\u{10FFFF}")) == "actor:\"\\u{10FFFF}\"")
        #expect(try Filter.copiedText(.actor, ObservedString("🙂 \u{5D0}")) == "actor:\"🙂 \u{5D0}\"")
        #expect(try Filter.copiedText(.actor, ObservedString("\u{301}x")) == "actor:\"\\u{301}x\"")
        #expect(try Filter.copiedText(.actor, ObservedString("\u{200B}\u{301}")) == "actor:\"\\u{200B}\\u{301}\"")
        #expect(try Filter.copiedText(.actor, ObservedString("\"\u{301}")) == "actor:\"\\\"\\u{301}\"")
        #expect(try Filter.copiedText(.actor, ObservedString("x\u{FFFC}")) == "actor:\"x\\u{FFFC}\"")
        let decomposed = try Filter.copiedText(.actor, ObservedString("e\u{301}"))
        #expect(scalars(decomposed) == scalars("actor:\"e\u{301}\""))
    }

    /// Every Unicode scalar, alone and after a letter. It may stand raw in quotes when it is not hidden, not syntax
    /// there, and, when it comes first, not a combining mark. Copied, it is written raw when it may be and escaped when
    /// it may not, and what is written reads back as exactly itself. Written raw where it may not be, it is refused.
    ///
    /// There are over a million, so each step does no more than it must. Those after a letter are copied and read
    /// 800 to a name. One alone is read without its key: the key is the same for them all, and most of the work.
    @Test(arguments: UInt32(0) ... 16)
    func `every scalar copies exactly and is refused raw only when it must be`(plane: UInt32) {
        let all = (plane << 16 ... plane << 16 | 0xFFFF).compactMap(Unicode.Scalar.init)
        #expect(all.count == (plane == 0 ? 0x10000 - 0x800 : 0x10000))
        for start in stride(from: 0, to: all.count, by: 800) {
            let part = all[start ..< min(start + 800, all.count)]
            for scalar in part {
                Self.expectAlone(scalar)
            }
            guard !Self.copiesAfterLetters(part) else { continue }
            // One of them does not copy, or they do not together. Each is tried by itself, to name the one.
            let faulty = part.filter { !Self.copiesAfterLetters([$0]) }.map { "U+" + Self.hex($0) }
            Issue.record("after a letter, from U+\(Self.hex(part[start])): \(faulty)")
        }
    }

    private static func hex(_ scalar: Unicode.Scalar) -> String {
        String(scalar.value, radix: 16, uppercase: true)
    }

    private static func mayBeRaw(_ scalar: Unicode.Scalar, first: Bool) -> Bool {
        guard !FilterScalars.isHidden(scalar), scalar != "\"", scalar != "\\" else { return false }
        return !first || !FilterScalars.isCombiningMark(scalar)
    }

    /// The scalar as a copy must write it: as itself when it may stand raw, else as its escape.
    private static func written(_ scalar: Unicode.Scalar, raw: Bool) -> String {
        guard !raw else { return String(scalar) }
        return scalar == "\"" || scalar == "\\" ? "\\" + String(scalar) : "\\u{" + hex(scalar) + "}"
    }

    /// Whether text in quotes is refused when it is this start and then this scalar, raw.
    private static func isRefused(_ start: String, _ scalar: Unicode.Scalar) -> Bool {
        parseError("\"" + start + String(scalar) + "\"") != nil
    }

    /// Checks one scalar copied alone, and that it is refused raw, alone or after a letter, where it may not be raw.
    private static func expectAlone(_ scalar: Unicode.Scalar) {
        let raw = mayBeRaw(scalar, first: true)
        let quoted = "\"" + written(scalar, raw: raw) + "\""
        // Compared by their bytes: two `String`s are equal when they are canonically equivalent.
        let copied = try? FilterCopy.text(.actor, [scalar], isCut: false)
        if copied?.utf8.elementsEqual(("actor:" + quoted).utf8) != true {
            Issue.record("U+\(hex(scalar)) alone is not copied as it must be")
        }
        if (try? parsed(quoted))?.root != .term(.text(.exact([scalar]))) {
            Issue.record("U+\(hex(scalar)) alone does not read back")
        }
        if !raw, !isRefused("", scalar) {
            Issue.record("U+\(hex(scalar)) alone is read raw")
        }
        guard mayBeRaw(scalar, first: false) else {
            if !isRefused("x", scalar) {
                Issue.record("U+\(hex(scalar)) after a letter is read raw")
            }
            return
        }
        // A combining mark alone is an escape, so raw before the closing quote it has to be tried after a letter.
        if !raw, !copiesAfterLetters([scalar]) {
            Issue.record("U+\(hex(scalar)) after a letter and last does not copy")
        }
    }

    /// Whether one name of these scalars, each after a letter, is copied as it must be and reads back as itself.
    private static func copiesAfterLetters(_ part: ArraySlice<Unicode.Scalar>) -> Bool {
        let name = part.flatMap { ["x", $0] as [Unicode.Scalar] }
        let wanted = part.map { "x" + written($0, raw: mayBeRaw($0, first: false)) }.joined()
        guard let copied = try? FilterCopy.text(.actor, name, isCut: false),
              copied.utf8.elementsEqual(("actor:\"" + wanted + "\"").utf8) else { return false }
        return (try? parsed(copied))?.root == .term(.actor(.exact(name)))
    }

    @Test func `an empty name is refused`() {
        #expect(throws: FilterCopyRefusal.empty) { try Filter.copiedText(.actor, ObservedString("")) }
    }

    @Test func `a name Sight had to cut is refused, never copied cut`() {
        let long = ObservedString(String(repeating: "a", count: 5000))
        #expect(long.isTruncated)
        #expect(throws: FilterCopyRefusal.cut) { try Filter.copiedText(.host, long) }
    }

    /// A cut name keeps fewer than 4,096 scalars when its characters take more than one byte; it is refused all the
    /// same, with every key.
    @Test(arguments: FilterCopyKey.allCases)
    func `a cut name of many-byte characters is refused with every key`(key: FilterCopyKey) {
        for character in ["\u{E9}", "\u{4E2D}", "🙂", "e\u{301}"] {
            let long = ObservedString(String(repeating: character, count: 3000))
            #expect(long.isTruncated)
            #expect(long.untrusted.unicodeScalars.count < 4096)
            #expect(throws: FilterCopyRefusal.cut) { try Filter.copiedText(key, long) }
        }
    }

    @Test func `a value over the per-value limit is refused, never cut`() throws {
        let over = scalars(String(repeating: "a", count: 4097))
        #expect(throws: FilterCopyRefusal.tooLong) { try FilterCopy.text(.actor, over, isCut: false) }
        let atLimit = scalars(String(repeating: "\u{E9}", count: 2048))
        #expect(try FilterCopy.text(.actor, atLimit, isCut: false).hasPrefix("actor:\""))
    }
}
