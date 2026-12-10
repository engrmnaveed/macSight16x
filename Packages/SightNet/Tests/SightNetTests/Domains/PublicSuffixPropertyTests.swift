// SPDX-License-Identifier: Apache-2.0

@testable import SightCore
@testable import SightNet
import Testing

/// The fast lookup equals the publisher's seven steps applied literally: on every rule of the bundled list with
/// labels put in front of it, on random hosts, and on random lists made from a seed.
@Suite("Public suffix lookup against the publisher's algorithm")
struct PublicSuffixPropertyTests {
    /// What the fast lookup and the reference say about one host, compared as text so a mismatch can be printed.
    struct Answers: Equatable {
        var suffixLabels: [Int]
        var registrable: [String]
    }

    static func fast(_ list: PublicSuffixList, _ host: HostName) -> Answers {
        var answers = Answers(suffixLabels: [], registrable: [])
        for sections in PublicSuffixSections.allCases {
            answers.suffixLabels.append(list.publicSuffix(of: host, in: sections)?.labelCount ?? -1)
            switch list.registrableDomain(of: host, in: sections) {
            case let .domain(domain): answers.registrable.append(domain.untrusted)
            case .none: answers.registrable.append("(none)")
            case .notKnown: answers.registrable.append("(not known)")
            }
        }
        return answers
    }

    static func reference(_ rules: ReferenceSuffixRules, _ text: String) -> Answers {
        let labels = ReferenceSuffixRules.labels(text)
        let matching = rules.matching(labels)
        var answers = Answers(suffixLabels: [], registrable: [])
        for sections in PublicSuffixSections.allCases {
            let count = ReferenceSuffixRules.publicSuffixLabels(matching: matching, in: sections)
            answers.suffixLabels.append(count)
            answers.registrable.append(ReferenceSuffixRules.registrableDomain(labels, suffixLabels: count) ?? "(none)")
        }
        return answers
    }

    /// Compares the two on each host, and returns the hosts where they differ (at most a few, for the message).
    static func mismatches(
        _ list: PublicSuffixList,
        _ rules: ReferenceSuffixRules,
        _ hosts: some Sequence<String>
    ) -> (checked: Int, differing: [String]) {
        var checked = 0
        var differing: [String] = []
        for text in hosts {
            guard let host = HostName(ObservedString(text)) else {
                differing.append("not a host name: \(text)")
                continue
            }
            checked += 1
            let fast = fast(list, host)
            let reference = reference(rules, text)
            if fast != reference, differing.count < 8 {
                differing.append("\(text): fast \(fast), reference \(reference)")
            }
        }
        return (checked, differing)
    }

    /// Labels put in front of rules: some the list itself uses under wildcards and exceptions, and plain ones.
    static let prefixes = ["www", "city", "a", "b-1", "0", "xn--p1ai", "_x", "co"]

    /// A rule as a host: its wildcard label, if any, replaced by a label.
    static func hostText(from rule: ReferenceSuffixRules.Rule, wildcard: String) -> String {
        rule.labels
            .map { $0 == ReferenceSuffixRules.wildcard ? wildcard : asciiText($0) }
            .joined(separator: ".")
    }

    @Test func `on every rule of the bundled list, with none, one and two labels in front, both agree`() {
        let rules = ReferenceSuffixRules(text: BundledList.text)
        #expect(rules.rules.count == BundledList.list.ruleCount)
        var random = SuffixRandom(state: 0x5EED_0001)
        var hosts: [String] = []
        for rule in rules.rules {
            let base = Self.hostText(from: rule, wildcard: random.pick(Self.prefixes))
            hosts.append(base)
            hosts.append(random.pick(Self.prefixes) + "." + base)
            hosts.append(random.pick(Self.prefixes) + "." + random.pick(Self.prefixes) + "." + base)
        }
        let result = Self.mismatches(BundledList.list, rules, hosts)
        print("Bundled list: \(rules.rules.count) rules, \(result.checked) hosts compared in both sections")
        #expect(result.checked == rules.rules.count * 3)
        #expect(result.differing.isEmpty, "seed 0x5EED0001: \(result.differing)")
    }

    @Test func `on random hosts made from the bundled list's labels, both agree`() {
        let rules = ReferenceSuffixRules(text: BundledList.text)
        let labels = Array(Set(rules.rules.flatMap(\.labels))).filter { $0 != ReferenceSuffixRules.wildcard }
            .map { asciiText($0) }.sorted()
        let seed: UInt64 = 0x5EED_0002
        var random = SuffixRandom(state: seed)
        var hosts: [String] = []
        for _ in 0 ..< 4000 {
            var parts: [String] = []
            for _ in 0 ..< 1 + random.below(6) {
                parts.append(random.chance(80) ? random.pick(labels) : random.pick(Self.prefixes))
            }
            if NameBytes.isDigit(parts[parts.count - 1].utf8.first ?? 0) {
                parts.append("example")
            }
            hosts.append(parts.joined(separator: "."))
        }
        let result = Self.mismatches(BundledList.list, rules, hosts)
        #expect(result.differing.isEmpty, "seed \(seed): \(result.differing)")
    }

    @Test func `on random lists with nested wildcards and exceptions in both sections, both agree`() throws {
        var compared = 0
        for seed in UInt64(0) ..< 300 {
            let list = RandomSuffixList(seed: seed)
            let text = SuffixFixture.text(icann: list.icann, private: list.privateRules)
            let product = PublicSuffixList(checkedBytes: Array(text.utf8))
            try #require(product.refusal == nil, "seed \(seed): the reader refused a valid list")
            let rules = ReferenceSuffixRules(text: text)
            var random = SuffixRandom(state: seed &+ 0xBEEF)
            let hosts = (0 ..< 60).map { _ in list.host(using: &random) }
            for host in hosts {
                let matching = rules.matching(ReferenceSuffixRules.labels(host))
                for sections in PublicSuffixSections.allCases {
                    #expect(ReferenceSuffixRules.exceptionCount(matching: matching, in: sections) <= 1)
                }
            }
            let result = Self.mismatches(product, rules, hosts)
            compared += result.checked
            #expect(result.differing.isEmpty, "seed \(seed): \(result.differing)")
        }
        print("Random lists: 300 seeds, \(compared) hosts compared in both sections")
    }

    @Test func `a registrable domain ends the host at a label, one label longer than the public suffix`() throws {
        let rules = ReferenceSuffixRules(text: BundledList.text)
        var random = SuffixRandom(state: 0x5EED_0003)
        for _ in 0 ..< 3000 {
            let rule = random.pick(rules.rules)
            var text = Self.hostText(from: rule, wildcard: random.pick(Self.prefixes))
            for _ in 0 ..< random.below(3) {
                text = random.pick(Self.prefixes) + "." + text
            }
            let name = try host(text)
            for sections in PublicSuffixSections.allCases {
                let first = BundledList.list.registrableDomain(of: name, in: sections)
                #expect(BundledList.list.registrableDomain(of: name, in: sections) == first)
                let suffix = try #require(BundledList.list.publicSuffix(of: name, in: sections))
                #expect(name.bytes.hasByteSuffix(suffix.bytes))
                switch first {
                case let .domain(domain):
                    #expect(domain.labelCount == suffix.labelCount + 1, "\(text)")
                    #expect(name.bytes == domain.bytes || name.bytes.hasByteSuffix([NameBytes.dot] + domain.bytes))
                    #expect(domain.bytes.hasByteSuffix([NameBytes.dot] + suffix.bytes))
                case .none:
                    #expect(name == suffix, "\(text)")
                case .notKnown:
                    Issue.record("the bundled list was refused")
                }
            }
        }
    }
}

/// A list drawn from a seed, out of small pools of labels so that its rules nest: plain rules, wildcards and
/// exceptions in both sections. It is always one the reader accepts: no rule twice, every exception under a
/// wildcard of its own section, no exception under another.
struct RandomSuffixList {
    static let pool = ["example", "test", "co", "a", "b", "x", "city", "www"]

    var icann: [String] = []
    var privateRules: [String] = []
    private var names: Set<String> = []
    private var exceptions: [String] = []
    private var wildcards: [(base: String, isPrivate: Bool)] = []

    init(seed: UInt64) {
        var random = SuffixRandom(state: seed)
        for _ in 0 ..< 4 + random.below(20) {
            let isPrivate = random.chance(40)
            let depth = 1 + random.below(3)
            let name = (0 ..< depth).map { _ in random.pick(Self.pool) }.joined(separator: ".")
            switch random.below(10) {
            case 0 ..< 5:
                add(name, as: name, isPrivate: isPrivate)
            case 5 ..< 8:
                if add("*." + name, as: "*." + name, isPrivate: isPrivate) {
                    wildcards.append((name, isPrivate))
                }
            default:
                guard !wildcards.isEmpty else { continue }
                let parent = random.pick(wildcards)
                let exception = random.pick(Self.pool) + "." + parent.base
                let nested = exceptions.contains { exception.hasSuffix("." + $0) || $0.hasSuffix("." + exception) }
                if !nested, add("!" + exception, as: exception, isPrivate: parent.isPrivate) {
                    exceptions.append(exception)
                }
            }
        }
    }

    /// Adds a rule unless its name is already taken. A plain rule and an exception for one name share it.
    @discardableResult
    private mutating func add(_ rule: String, as name: String, isPrivate: Bool) -> Bool {
        guard names.insert(name).inserted else { return false }
        if isPrivate {
            privateRules.append(rule)
        } else {
            icann.append(rule)
        }
        return true
    }

    /// A host of one to five labels from the pool, so that it often runs into the list's rules.
    func host(using random: inout SuffixRandom) -> String {
        (0 ..< 1 + random.below(5)).map { _ in random.pick(Self.pool) }.joined(separator: ".")
    }
}

extension [UInt8] {
    /// Whether the bytes end with `suffix`.
    func hasByteSuffix(_ suffix: [UInt8]) -> Bool {
        count >= suffix.count && self[(count - suffix.count)...].elementsEqual(suffix)
    }
}
