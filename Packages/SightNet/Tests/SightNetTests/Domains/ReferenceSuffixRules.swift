// SPDX-License-Identifier: Apache-2.0

@testable import SightNet

/// The publisher's algorithm applied literally, as the Format page states it ("Formal algorithm"), over rules read
/// from the list's text by a reader written apart from the product's.
///
/// It checks every rule against the host. Rules are kept in buckets by their last label only so that the tests run
/// in reasonable time: a rule's last label is never `*`, so a rule in another bucket cannot match.
/// It validates nothing; it is given only lists the product's reader accepts.
struct ReferenceSuffixRules {
    struct Rule {
        /// Left to right, in ASCII: Unicode labels are encoded as the product's reader encodes them, by the encoder
        /// the RFC samples test.
        var labels: [[UInt8]]
        var isException: Bool
        var isPrivate: Bool
    }

    static let wildcard = [UInt8(ascii: "*")]

    private(set) var rules: [Rule] = []
    private var buckets: [[UInt8]: [Rule]] = [:]

    /// Reads rules from the list's text: lines split at line feeds; comment lines start with `//`; a rule is the
    /// text before the first space or tab; the section is the one whose begin marker came last.
    init(text: String) {
        var isPrivate: Bool?
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if line == SuffixFixture.beginICANN {
                isPrivate = false
            } else if line == SuffixFixture.beginPrivate {
                isPrivate = true
            } else if line == SuffixFixture.endICANN || line == SuffixFixture.endPrivate {
                isPrivate = nil
            }
            if line.hasPrefix("//") {
                continue
            }
            var body = line.prefix { $0 != " " && $0 != "\t" }
            guard !body.isEmpty, let isPrivate else { continue }
            let isException = body.first == "!"
            if isException {
                body = body.dropFirst()
            }
            let labels = body.split(separator: ".", omittingEmptySubsequences: false).map(SuffixFixture.asciiLabel)
            rules.append(Rule(labels: labels, isException: isException, isPrivate: isPrivate))
        }
        for rule in rules {
            buckets[rule.labels.last ?? [], default: []].append(rule)
        }
    }

    /// "Definitions": a rule matches when "the domain contains as many or more labels than the rule", and each pair
    /// of labels from the right is "identical, or that the label from the rule is" `*`. An exception is matched as if
    /// its `!` were not there.
    static func matches(_ host: [[UInt8]], _ rule: Rule) -> Bool {
        guard host.count >= rule.labels.count else { return false }
        for offset in 1 ... rule.labels.count {
            let ruleLabel = rule.labels[rule.labels.count - offset]
            if ruleLabel != wildcard, ruleLabel != host[host.count - offset] {
                return false
            }
        }
        return true
    }

    /// Step 1 for both sections at once: every rule that matches the host.
    func matching(_ host: [[UInt8]]) -> [Rule] {
        let candidates = (buckets[host.last ?? []] ?? []) + (buckets[Self.wildcard] ?? [])
        return candidates.filter { Self.matches(host, $0) }
    }

    /// Steps 2 to 6: the number of labels of the host's public suffix under the rules of `sections`.
    static func publicSuffixLabels(matching all: [Rule], in sections: PublicSuffixSections) -> Int {
        // 1. Match domain against all rules and take note of the matching ones (only those of the sections asked).
        let matching = all.filter { sections == .icannAndPrivate || !$0.isPrivate }
        let prevailing: Rule = if matching.isEmpty {
            // 2. If no rules match, the prevailing rule is "*".
            Rule(labels: [wildcard], isException: false, isPrivate: false)
        } else if let exception = matching.first(where: \.isException) {
            // 3. If more than one rule matches, the prevailing rule is the one which is an exception rule.
            exception
        } else {
            // 4. If there is no matching exception rule, the prevailing rule is the one with the most labels.
            matching.max { $0.labels.count < $1.labels.count } ?? matching[0]
        }
        // 5. If the prevailing rule is a exception rule, modify it by removing the leftmost label.
        return prevailing.isException ? prevailing.labels.count - 1 : prevailing.labels.count
        // 6. The public suffix is the set of labels from the domain which match the labels of the prevailing rule.
    }

    /// Step 7: "The registered or registrable domain is the public suffix plus one additional label", as text, or
    /// `nil` if the host has no label more.
    static func registrableDomain(_ host: [[UInt8]], suffixLabels: Int) -> String? {
        guard host.count > suffixLabels else { return nil }
        return host.suffix(suffixLabels + 1).map { asciiText($0) }.joined(separator: ".")
    }

    /// The number of exceptions among the matching rules of `sections`. The format does not say which of two would
    /// prevail; the product's reader refuses lists where two could match one host.
    static func exceptionCount(matching all: [Rule], in sections: PublicSuffixSections) -> Int {
        all.count { $0.isException && (sections == .icannAndPrivate || !$0.isPrivate) }
    }

    /// A host's labels, left to right.
    static func labels(_ text: String) -> [[UInt8]] {
        text.split(separator: ".", omittingEmptySubsequences: false).map { Array($0.utf8) }
    }
}
