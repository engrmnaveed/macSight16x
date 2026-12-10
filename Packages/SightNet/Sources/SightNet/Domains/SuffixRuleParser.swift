// SPDX-License-Identifier: Apache-2.0

/// Reads one rule of the public suffix list, already cut at its first whitespace, into its encoded name and kind.
enum SuffixRuleParser {
    /// The ASCII Compatible Encoding prefix that marks a Punycode label in a host name.
    static let punycodePrefix = Array("xn--".utf8)

    /// The longest Punycode output that fits in a label once the prefix is added.
    static let punycodeBytes = PublicSuffixLimits.labelBytes - punycodePrefix.count

    /// Reads one rule, or throws the first rule of the format it breaks.
    static func parse(
        _ rule: ArraySlice<UInt8>,
        section: SuffixRule.Section
    ) throws(PublicSuffixRefusal) -> SuffixRule {
        // A leading `!` marks an exception rule ("Entry Specification"), which is then read without it
        // ("Definitions").
        var body = rule
        let isException = body.first == NameBytes.exclamation
        if isException {
            body = body.dropFirst()
            guard !body.isEmpty else { throw .badException }
        }
        guard !body.contains(NameBytes.exclamation) else { throw .badException }
        let labels = body.split(separator: NameBytes.dot, omittingEmptySubsequences: false)
        guard labels.allSatisfy({ !$0.isEmpty }) else { throw .emptyLabel }
        let isWildcard = try hasWildcard(labels, isException: isException)
        // An exception's leftmost label is removed when it prevails (algorithm step 5), so it needs two labels.
        guard !isException || labels.count >= 2 else { throw .badException }

        // A wildcard's name is its base, without the `*.`; with it, the rule must still fit in a host name. The
        // length is checked as each label is added, so the name never grows past the limit.
        let available = PublicSuffixLimits.ruleBytes - (isWildcard ? 2 : 0)
        var name: [UInt8] = []
        for label in labels.dropFirst(isWildcard ? 1 : 0) {
            if !name.isEmpty {
                name.append(NameBytes.dot)
            }
            let encoded = try encode(label)
            guard name.count + encoded.count <= available else { throw .ruleTooLong }
            name.append(contentsOf: encoded)
        }
        let kind: SuffixRule.Kind = isWildcard ? .wildcard : isException ? .exception : .plain
        return SuffixRule(name: name, kind: kind, section: section)
    }

    /// Whether the rule is a wildcard rule. A wildcard must be the leftmost label and the whole label ("Entry
    /// Specification"); the page's invalid entries include two wildcards, a nested one and one joined to text. A rule
    /// of `*` alone would be the default rule (algorithm step 2), which the list never needs to write.
    private static func hasWildcard(
        _ labels: [ArraySlice<UInt8>],
        isException: Bool
    ) throws(PublicSuffixRefusal) -> Bool {
        var isWildcard = false
        for (index, label) in labels.enumerated() where label.contains(NameBytes.asterisk) {
            guard index == 0, label.count == 1, labels.count > 1 else { throw .badWildcard }
            guard !isException else { throw .badException }
            isWildcard = true
        }
        return isWildcard
    }

    /// One label in ASCII: as it is, or `xn--` and its Punycode if it has a byte past ASCII.
    ///
    /// Rules are compared in lower case and Punycode, RFC 3492 ("Formal algorithm"), and the list writes "Unicode, not
    /// Punycode forms" ("Entry Specification"), so a label already in Punycode is refused. Whether a Unicode label is
    /// NFC and lower case needs Unicode tables, so a test checks that on the bundled file, not the app at run time.
    private static func encode(_ label: ArraySlice<UInt8>) throws(PublicSuffixRefusal) -> [UInt8] {
        guard label.contains(where: { $0 >= NameBytes.firstNonASCII }) else {
            for byte in label {
                try checkASCII(byte)
            }
            guard label.count <= PublicSuffixLimits.labelBytes else { throw .labelTooLong }
            guard !label.starts(with: punycodePrefix) else { throw .punycodeInList }
            return Array(label)
        }
        // The reader checked the line as UTF-8 already.
        guard let text = String(validating: label, as: UTF8.self) else { throw .notUTF8 }
        for scalar in text.unicodeScalars where scalar.isASCII {
            try checkASCII(UInt8(scalar.value))
        }
        guard let encoded = Punycode.encode(text.unicodeScalars.map(\.value), maximumBytes: punycodeBytes) else {
            throw .labelTooLong
        }
        return punycodePrefix + encoded
    }

    /// Refuses an ASCII byte in a label that is not a lower-case letter, a digit or a hyphen.
    private static func checkASCII(_ byte: UInt8) throws(PublicSuffixRefusal) {
        guard NameBytes.isLowerLetter(byte) || NameBytes.isDigit(byte) || byte == NameBytes.hyphen else {
            throw NameBytes.isUpperLetter(byte) ? .upperCase : .byteNotAllowed
        }
    }
}
