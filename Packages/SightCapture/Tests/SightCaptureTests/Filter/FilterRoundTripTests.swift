// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import SightNet
import Testing

/// Printing then parsing gives the same filter, for filters generated from every key, nested `and`, `or` and `not`,
/// and text from the hostile alphabet. "The same" is `==` on `Filter`: the same subject and the same tree, `and` and
/// `or` flattened and in written order, text values the same kind (exact, folded or a pattern) and the same scalars in
/// the same order, numbers by value, hosts by their bytes, addresses by their bytes and length.
@Suite(.timeLimit(.minutes(3))) // limit: it only computes, so past this an input ran away
struct FilterRoundTripTests {
    static let seeds: Range<UInt64> = 0 ..< 5000

    @Test func `every generated filter prints as text that parses to the same filter`() {
        var terms = 0
        for seed in Self.seeds {
            for subject in FilterSubject.allCases {
                var generator = FilterGenerator(random: SeededGenerator(state: seed), subject: subject)
                let filter = Filter(subject: subject, root: generator.node(depth: 0))
                terms += generator.terms
                expectRoundTrip(filter, "seed \(seed), \(subject)")
            }
        }
        // The generator makes filters of many terms, not only single ones.
        #expect(terms > Self.seeds.count * 4)
    }

    /// Every value a term of a closed kind can hold prints as text that reads back: each TLS version with each
    /// relation and `none`, each verdict, protocol and direction, and `has:` with each key of each subject. No value
    /// of these types can be made that the printer cannot write.
    @Test func `every value of a closed kind prints and reads back`() {
        var terms: [FilterTerm] = [.tls(.notUsed), .direction(.outbound), .direction(.inbound)]
        for version in FilterTLSVersion.allCases {
            for relation in FilterRelation.allCases {
                terms.append(.tls(.version(FilterComparison(relation, version))))
            }
        }
        terms += FilterVerdict.allCases.map { .verdict($0) }
        terms += FilterProtocol.allCases.map { .protocol($0) }
        for term in terms {
            expectRoundTrip(Filter(subject: .connections, root: .term(term)))
        }
        for subject in FilterSubject.allCases {
            for key in FilterKey.allCases where key != .has && key.subjects.contains(subject) {
                expectRoundTrip(Filter(subject: subject, root: .term(.has(key))))
            }
        }
    }

    @Test func `a TLS version is one the language names, and maps to the version on the wire`() throws {
        #expect(FilterTLSVersion.allCases.map(\.rawValue) == ["1.0", "1.1", "1.2", "1.3"])
        let wire: [TLSProtocolVersion] = [.tls10, .tls11, .tls12, .tls13]
        #expect(FilterTLSVersion.allCases.map(\.protocolVersion) == wire)
        for version in FilterTLSVersion.allCases {
            #expect(FilterTLSVersion(version.protocolVersion) == version)
        }
        #expect(FilterTLSVersion(.ssl30) == nil)
        for raw: UInt16 in [0x0305, 0x03FF] {
            let unnamed = try #require(TLSProtocolVersion(rawValue: raw))
            #expect(FilterTLSVersion(unnamed) == nil)
        }
        #expect(FilterTLSVersion.tls10 < .tls13)
    }

    @Test func `the empty filter prints as nothing and parses back`() throws {
        let empty = Filter(subject: .connections, root: nil)
        #expect(empty.text.isEmpty)
        #expect(try parsed("") == empty)
    }
}

/// Makes filters the parser could make: within the limits, `and` never directly inside `and` nor `or` inside `or`,
/// folded text only of scalars a bare word may have, and no plain word that is a keyword or has a colon or a star.
struct FilterGenerator {
    var random: SeededGenerator
    let subject: FilterSubject
    var terms = 0

    /// Scalars a bare word may hold, beside the letters: none is a separator, reserved, or hard to see.
    static let bare: [String] = [
        "a", "B", "z", "0", "9", "-", ".", "_", "/", "'", "#", "@", "+", "~", "\u{E9}", "\u{212A}", "🙂", "\u{5D0}",
        "\u{301}", "and", "or", "not", "Not",
    ]

    mutating func node(depth: Int) -> FilterNode {
        // Past 36 terms every new node is a term; the lists still open add at most three each at four depths.
        guard depth < 4, terms < 36 else { return .term(term()) }
        switch random.below(10) {
        case 0:
            return .not(node(depth: depth + 1))
        case 1, 2:
            return .all(children(depth: depth, or: false))
        case 3, 4:
            return .any(children(depth: depth, or: true))
        default:
            return .term(term())
        }
    }

    /// Two to four parts, a part of the same kind taken apart into its own parts, as the parser does.
    private mutating func children(depth: Int, or isOr: Bool) -> [FilterNode] {
        (0 ..< 2 + random.below(3)).flatMap { _ -> [FilterNode] in
            let part = node(depth: depth + 1)
            switch part {
            case let .any(inner) where isOr: return inner
            case let .all(inner) where !isOr: return inner
            default: return [part]
            }
        }
    }

    // One flat case for each key.
    // swiftlint:disable:next cyclomatic_complexity
    mutating func term() -> FilterTerm {
        terms += 1
        let keys = FilterKey.allCases.filter { $0.subjects.contains(subject) }
        guard random.chance(85) else { return .text(plainText()) }
        switch random.pick(keys) {
        case .actor: return .actor(text())
        case .process: return .process(text())
        case .session: return .session(text())
        case .rule: return .rule(text())
        case .host: return .host(host())
        case .address: return .address(address())
        case .port: return .port(comparison(UInt16(truncatingIfNeeded: random.next())))
        case .pid: return .pid(Int32(1 + random.below(Int(Int32.max))))
        case .dir: return .direction(random.chance(50) ? .outbound : .inbound)
        case .protocol: return .protocol(random.pick(FilterProtocol.allCases))
        case .tls: return .tls(random.chance(20) ? .notUsed : .version(comparison(random.pick(Self.versions))))
        case .verdict: return .verdict(random.pick(FilterVerdict.allCases))
        case .sent: return .sent(comparison(amount(units: Self.sizeUnits)))
        case .received: return .received(comparison(amount(units: Self.sizeUnits)))
        case .bytes: return .bytes(comparison(amount(units: Self.sizeUnits)))
        case .length: return .length(comparison(amount(units: Self.sizeUnits)))
        case .duration: return .duration(comparison(amount(units: Self.durationUnits)))
        case .has: return .has(random.pick(keys.filter { $0 != .has }))
        }
    }

    static let versions = FilterTLSVersion.allCases
    static let sizeUnits: [UInt64] = [1, 1000, 1_000_000, 1_000_000_000, 1_000_000_000_000]
    static let durationUnits: [UInt64] = [1, 1000, 60000, 3_600_000, 86_400_000]

    mutating func comparison<Value>(_ value: Value) -> FilterComparison<Value> {
        FilterComparison(random.pick(FilterRelation.allCases), value)
    }

    /// A number of one of the units, often with a fraction, at times an edge.
    mutating func amount(units: [UInt64]) -> UInt64 {
        switch random.below(6) {
        case 0: return [0, 1, 999, 1000, UInt64.max, UInt64.max - 1][random.below(6)]
        case 1: return random.next()
        default:
            let unit = random.pick(units)
            let whole = UInt64(random.below(100_000))
            let fraction = unit >= 1000 ? UInt64(random.below(1000)) * (unit / 1000) : 0
            return whole * unit + fraction
        }
    }

    /// A text value of any kind for a key.
    mutating func text() -> FilterText {
        switch random.below(3) {
        case 0:
            return .exact(scalars(HostileText.name(using: &random)))
        case 1:
            return .folded(bareScalars(allowingColon: true))
        default:
            var segments = (0 ..< 2 + random.below(3)).map { _ in
                random.chance(30) ? [] : bareScalars(allowingColon: true)
            }
            if segments.allSatisfy(\.isEmpty) {
                segments[0] = bareScalars(allowingColon: true)
            }
            return .pattern(segments)
        }
    }

    /// Plain text: exact, or folded with no colon and not a keyword.
    mutating func plainText() -> FilterText {
        if random.chance(50) {
            return .exact(scalars(HostileText.name(using: &random)))
        }
        while true {
            let candidate = bareScalars(allowingColon: false)
            let word = String(String.UnicodeScalarView(candidate)).lowercased()
            if !["and", "or", "not"].contains(word) {
                return .folded(candidate)
            }
        }
    }

    /// Bare text, never starting with a combining mark: bare text starts a value or follows a star.
    mutating func bareScalars(allowingColon: Bool) -> [Unicode.Scalar] {
        let pieces = allowingColon ? Self.bare + [":"] : Self.bare
        let bare = scalars((0 ..< 1 + random.below(5)).map { _ in random.pick(pieces) }.joined())
        return bare.first.map(FilterScalars.isCombiningMark) == true ? ["a"] + bare : bare
    }

    mutating func host() -> FilterHost {
        let labels = (0 ..< 1 + random.below(4)).map { _ in
            random.pick(["github", "API", "a", "x-1", "_dmarc", "registry", "npmjs", "ORG", "co"])
        }
        let name = HostName(ObservedString(labels.joined(separator: ".")))
        switch (random.below(3), name) {
        case let (0, name?): return .name(name)
        case let (1, name?): return .domain(name)
        default: return .quoted(scalars(HostileText.name(using: &random)))
        }
    }

    mutating func address() -> AddressPrefix {
        let isFour = random.chance(50)
        let octets = (0 ..< (isFour ? 4 : 16)).map { _ in random.chance(40) ? 0 : UInt8(random.below(256)) }
        let text = (isFour ? octets.map { String($0) }.joined(separator: ".") : octets.chunked2())
            + "/" + String(random.below(isFour ? 33 : 129))
        do throws(AddressTextRefusal) {
            return try AddressPrefix(text: text)
        } catch {
            if case let .bitsPastPrefix(prefix) = error {
                return prefix
            }
            Issue.record("generated address text \(text) is refused: \(error)")
            return try! AddressPrefix(text: "0.0.0.0/0")
        }
    }
}

extension [UInt8] {
    /// Sixteen bytes as eight groups of hex, uncompressed.
    func chunked2() -> String {
        stride(from: 0, to: count, by: 2).map { String(UInt16(self[$0]) << 8 | UInt16(self[$0 + 1]), radix: 16) }
            .joined(separator: ":")
    }
}
