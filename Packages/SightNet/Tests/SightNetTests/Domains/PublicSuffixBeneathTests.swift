// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightNet
import Testing

/// Which names have a public suffix beneath them, as the list works out once when it is loaded (destinations.md §1.4,
/// §6.1): a name above a rule of either section, or a wildcard's base or a name above it. The knowledge base refuses
/// such a name as a service's own domain.
@Suite("Names with a public suffix beneath them")
struct PublicSuffixBeneathTests {
    /// Names of the registrable-domain tests' list (`PublicSuffixListTests`), and whether a suffix is beneath each.
    static let table: [DomainCase<String, Bool>] = [
        DomainCase("one label above ICANN rules", "example", true),
        DomainCase("an ICANN rule with a private rule under it", "co.example", true),
        DomainCase("a private rule with nothing under it", "pages.example", false),
        DomainCase("a private rule under an ICANN rule", "user.co.example", false),
        DomainCase("a name under a rule, with nothing under it", "shop.co.example", false),
        DomainCase("a wildcard's base", "wild.example", true),
        DomainCase("a name a wildcard makes a suffix", "x.wild.example", false),
        DomainCase("an exception to a wildcard", "keep.wild.example", false),
        DomainCase("a name under an exception", "a.keep.wild.example", false),
        DomainCase("one label above a private wildcard", "test", true),
        DomainCase("a private wildcard's base", "cdn.test", true),
        DomainCase("an exception to a private wildcard", "origin.cdn.test", false),
        DomainCase("a name the private wildcard makes a suffix", "x.cdn.test", false),
        DomainCase("a name no rule is near", "site.invalid", false),
        DomainCase("a one-label name no rule is under", "invalid", false),
        DomainCase("a name that ends like a rule, not at a label", "xco.example", false),
        DomainCase("a name that only begins like a wildcard's base", "wild.examples", false),
    ]

    @Test(arguments: table)
    func `a name has a suffix beneath it only if a rule is under it or a wildcard is on or under it`(
        _ row: DomainCase<String, Bool>
    ) throws {
        #expect(try PublicSuffixListTests.list
            .publicSuffix(beneath: host(row.input)) == (row.expected ? .present : .absent))
    }

    @Test func `a Unicode rule counts in its ASCII form`() throws {
        let list = SuffixFixture.list(icann: ["example", "\u{0436}.shop.example"])
        let label = try SuffixFixture.encoded("\u{0436}")

        #expect(try list.publicSuffix(beneath: host("shop.example")) == .present)
        #expect(try list.publicSuffix(beneath: host("\(label).shop.example")) == .absent)
    }

    @Test func `a list that was refused or not read answers not known for every name, never no`() throws {
        let refused = SuffixFixture.list(icann: ["example", "Example"])
        let mismatched = PublicSuffixList(bundled: BundledList.bytes, sha256: [UInt8](repeating: 0, count: 32))
        #expect(refused.refusal == .upperCase)
        #expect(mismatched.refusal == .digestMismatch)
        for list in [refused, mismatched, PublicSuffixList.notRead] {
            for row in Self.table {
                #expect(try list.publicSuffix(beneath: host(row.input)) == .notKnown, "\(row.name)")
            }
            #expect(try list.publicSuffix(beneath: host("fastly.net")) == .notKnown)
        }
    }

    @Test func `the names that mark nothing still give every registrable domain they gave before`() throws {
        for row in PublicSuffixListTests.table {
            #expect(try registrable(PublicSuffixListTests.list, row.host, .icann) == row.icannOnly, "\(row.host)")
            #expect(try registrable(PublicSuffixListTests.list, row.host, .icannAndPrivate) == row.both, "\(row.host)")
        }
    }

    // MARK: Against names worked out apart from the index

    /// Every name a rule of the reference sits beneath, as text: for a plain rule or an exception, every name it is
    /// strictly under; for a wildcard, its base and every name above that. Each rule's names are listed in full, apart
    /// from the product's index, which stops at the first name already marked. An exception counts too, though its
    /// wildcard marks the same names.
    static func referenceMarked(_ rules: [ReferenceSuffixRules.Rule]) -> Set<String> {
        var marked: Set<String> = []
        for rule in rules {
            // A plain rule or an exception less its leftmost label, or a wildcard less its `*`.
            let below = rule.labels.dropFirst().map { asciiText($0) }
            for count in 0 ..< below.count {
                marked.insert(below[count...].joined(separator: "."))
            }
        }
        return marked
    }

    /// Every name a rule can mark, and a few beside them: each rule with its wildcard replaced, each of its ancestors,
    /// and each of those with a label in front.
    static func names(around rules: [ReferenceSuffixRules.Rule]) -> [String] {
        var names: Set<String> = []
        for rule in rules {
            let labels = rule.labels.map { $0 == ReferenceSuffixRules.wildcard ? "w" : asciiText($0) }
            for start in labels.indices {
                let name = labels[start...].joined(separator: ".")
                names.insert(name)
                names.insert("q." + name)
            }
        }
        return names.sorted()
    }

    static func mismatches(_ list: PublicSuffixList, _ rules: ReferenceSuffixRules) throws -> (Int, [String]) {
        var differing: [String] = []
        let names = Self.names(around: rules.rules)
        let marked = Self.referenceMarked(rules.rules)
        for text in names {
            let expected = marked.contains(text)
            if try list.publicSuffix(beneath: host(text)) != (expected ? .present : .absent), differing.count < 8 {
                differing.append("\(text): expected \(expected)")
            }
        }
        return (names.count, differing)
    }

    @Test func `on the bundled list, the index agrees with a scan of every rule`() throws {
        let rules = ReferenceSuffixRules(text: BundledList.text)
        let (checked, differing) = try Self.mismatches(BundledList.list, rules)
        var marked = 0
        for text in Self.names(around: rules.rules)
            where try BundledList.list.publicSuffix(beneath: host(text)) == .present
        {
            marked += 1
        }
        print("Bundled list: \(checked) names compared, \(marked) with a public suffix beneath them")

        #expect(differing.isEmpty, "\(differing)")
        #expect(try BundledList.list.publicSuffix(beneath: host("global.ssl.fastly.net")) == .absent)
        #expect(try BundledList.list.publicSuffix(beneath: host("fastly.net")) == .present)
        #expect(try BundledList.list.publicSuffix(beneath: host("kawasaki.jp")) == .present)
        #expect(try BundledList.list.publicSuffix(beneath: host("city.kawasaki.jp")) == .absent)
    }

    @Test func `on random lists with nested wildcards and exceptions in both sections, the index agrees`() throws {
        var compared = 0
        for seed in UInt64(0) ..< 300 {
            let random = RandomSuffixList(seed: seed)
            let text = SuffixFixture.text(icann: random.icann, private: random.privateRules)
            let list = PublicSuffixList(checkedBytes: Array(text.utf8))
            try #require(list.refusal == nil, "seed \(seed)")
            let (checked, differing) = try Self.mismatches(list, ReferenceSuffixRules(text: text))
            compared += checked
            #expect(differing.isEmpty, "seed \(seed): \(differing)")
        }
        print("Random lists: 300 seeds, \(compared) names compared")
    }
}
