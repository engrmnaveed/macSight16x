// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import SightNet
import Testing

/// Seeded hostile input: random bytes, random scalars from an alphabet weighted towards syntax and hidden characters,
/// and valid filters cut, changed and spliced. The parser never traps or hangs; it returns a filter, which then prints
/// and reads back the same, or an error whose position lies within the input.
@Suite(.timeLimit(.minutes(3))) // limit: it only computes, so past this an input ran away
struct FilterRandomInputTests {
    static let seeds: Range<UInt64> = 0 ..< 10000

    /// Valid filters the mutations start from.
    static let valid: [String] = FilterParserTableTests.connections.map(\.0).filter { !$0.isEmpty } + [
        "actor:\"Claude Code\" and (host:*.github.com or address:2001:db8::/32) not verdict:held sent:>=1.5MB",
        "\"a\\u{202E}b\" or process:node* duration:<2min tls:>=1.2 port:443",
    ]

    /// Pieces random text is built from: syntax, keywords, keys, escapes, hidden and right-to-left characters.
    static let pieces: [String] = [
        " ", " ", "\t", "\n", "(", ")", "\"", "\\", ":", "*", "<", ">", "=", "!", "&", "|", ",", "-", ".", "/",
        "and", "or", "not", "AND", "a", "b", "1", "0", "ff", "KB", "ms", "min", "1.5",
        "actor:", "host:", "port:", "sent:", "address:", "tls:", "has:", "length:", "verdict:", "dir:", "duration:",
        "\\u{", "}", "\\u{41}", "\\u{D800}", "\\u{110000}", "\\\"", "\\\\",
        "\u{0}", "\u{200B}", "\u{200D}", "\u{202E}", "\u{2066}", "\u{FEFF}", "\u{A0}", "\u{2028}", "\u{E0041}",
        "\u{FE0F}", "\u{2800}", "\u{301}", "\u{E9}", "🙂", "\u{5D0}", "\u{FFFD}", "\u{10FFFF}",
    ]

    enum Kind: CaseIterable {
        case bytes
        case pieces
        case cut
        case inserted
        case removed
        case spliced
    }

    /// Bytes read as UTF-8, each sequence that is not UTF-8 read as U+FFFD, as text from a paste would be.
    static func repaired(_ bytes: [UInt8]) -> String {
        var decoder = UTF8()
        var iterator = bytes.makeIterator()
        var text = String.UnicodeScalarView()
        while true {
            switch decoder.decode(&iterator) {
            case let .scalarValue(scalar): text.append(scalar)
            case .error: text.append("\u{FFFD}")
            case .emptyInput: return String(text)
            }
        }
    }

    static func input(seed: UInt64) -> String {
        var random = SeededGenerator(state: seed)
        switch Kind.allCases[random.below(Kind.allCases.count)] {
        case .bytes:
            let bytes = (0 ..< random.below(80)).map { _ in UInt8(truncatingIfNeeded: random.next()) }
            return repaired(bytes)
        case .pieces:
            return (0 ..< random.below(30)).map { _ in random.pick(pieces) }.joined()
        case .cut:
            let base = scalars(random.pick(valid))
            return text(base.prefix(random.below(base.count + 1)))
        case .inserted:
            var base = scalars(random.pick(valid))
            for _ in 0 ..< 1 + random.below(3) {
                base.insert(contentsOf: random.pick(pieces).unicodeScalars, at: random.below(base.count + 1))
            }
            return text(base)
        case .removed:
            var base = scalars(random.pick(valid))
            for _ in 0 ..< 1 + random.below(3) where !base.isEmpty {
                base.remove(at: random.below(base.count))
            }
            return text(base)
        case .spliced:
            let first = scalars(random.pick(valid))
            let second = scalars(random.pick(valid))
            return text(first.prefix(random.below(first.count + 1)) + second.suffix(random.below(second.count + 1)))
        }
    }

    @Test func `random input parses to a filter that reads back, or is refused with a position inside it`() {
        var parsedCount = 0
        var refusedCount = 0
        var reasons: Set<String> = []
        for seed in Self.seeds {
            let input = Self.input(seed: seed)
            for subject in FilterSubject.allCases {
                do throws(FilterError) {
                    let filter = try Filter(parsing: input, for: subject)
                    parsedCount += 1
                    expectRoundTrip(filter, "seed \(seed), \(subject)")
                    expectNoRawHidden(input, "seed \(seed), \(subject)")
                } catch {
                    refusedCount += 1
                    reasons.insert(String(describing: error.reason).prefix { $0 != "(" }.description)
                    #expect(
                        isWithin(error, scalarCount: input.unicodeScalars.count),
                        "seed \(seed): \(error.reason) at \(error.offset), \(error.length)"
                    )
                }
            }
        }
        // Both outcomes come up often, and the refusals are of many kinds.
        #expect(parsedCount > Self.seeds.count / 4)
        #expect(refusedCount > Self.seeds.count / 4)
        #expect(reasons.count >= 20)
    }

    @Test func `every valid filter cut at every scalar parses or is refused within it`() {
        for base in Self.valid {
            let all = scalars(base)
            for end in 0 ... all.count {
                let input = text(all.prefix(end))
                for subject in FilterSubject.allCases {
                    do throws(FilterError) {
                        try expectRoundTrip(Filter(parsing: input, for: subject))
                    } catch {
                        #expect(isWithin(error, scalarCount: end))
                    }
                }
            }
        }
    }

    @Test func `a reserved or hidden character put at every place is refused or parses`() {
        let inserted: [Unicode.Scalar] = ["(", ")", "\"", "\\", "<", ">", "=", "!", "&", "|", ",", "\u{202E}", "\u{0}"]
        for base in Self.valid.prefix(40) {
            let all = scalars(base)
            for place in 0 ... all.count {
                for scalar in inserted {
                    var changed = all
                    changed.insert(scalar, at: place)
                    let input = text(changed)
                    do throws(FilterError) {
                        try expectRoundTrip(Filter(parsing: input, for: .connections))
                        // A hidden character put anywhere, inside quotes or out, is always refused.
                        expectNoRawHidden(input)
                    } catch {
                        #expect(isWithin(error, scalarCount: changed.count))
                    }
                }
            }
        }
    }
}
