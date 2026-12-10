// SPDX-License-Identifier: Apache-2.0

/// Reads the public suffix list's bytes into rules, refusing the whole list if anything is off.
///
/// The list is untrusted input until its digest is checked, and is read as if it still were: one loop over bytes, no
/// pattern and no recursion, with every limit of `PublicSuffixLimits` checked before the memory it bounds is taken.
/// The format is the publisher's, from the list's Format page; the part of that page each rule comes from is named
/// beside it ("Entry Specification", "Definitions", "Formal algorithm", "Divisions").
enum SuffixListReader {
    /// The four section markers, each a whole line. The list is "subdivided, using markers in the comments"
    /// ("Divisions"); the exact text is the bundled copy's.
    static let markers: [[UInt8]] = [
        Array("// ===BEGIN ICANN DOMAINS===".utf8),
        Array("// ===END ICANN DOMAINS===".utf8),
        Array("// ===BEGIN PRIVATE DOMAINS===".utf8),
        Array("// ===END PRIVATE DOMAINS===".utf8),
    ]

    /// The byte order mark in UTF-8.
    static let byteOrderMark: [UInt8] = [0xEF, 0xBB, 0xBF]

    /// Reads every rule, or throws the first rule of the format the file breaks.
    static func read(_ bytes: [UInt8]) throws(PublicSuffixRefusal) -> [SuffixRule] {
        guard bytes.count <= PublicSuffixLimits.fileBytes else { throw .tooLarge }
        // "The list is encoded using UTF-8" (publicsuffix.org/list). A byte order mark is not part of any rule.
        guard !bytes.starts(with: byteOrderMark) else { throw .byteOrderMark }
        var lines = Lines()
        var lineStart = 0
        while lineStart < bytes.count {
            let lineEnd = try endOfLine(in: bytes, from: lineStart)
            try lines.read(bytes[lineStart ..< lineEnd])
            lineStart = lineEnd + 1
        }
        guard lines.markersSeen == markers.count else { throw .sectionMarkers }
        try SuffixRuleChecks.checkAgainstEachOther(lines.rules)
        return lines.rules
    }

    /// The index of the line feed that ends the line starting at `start`, or the end of the file. A line is refused
    /// as soon as it passes `PublicSuffixLimits.lineBytes`, so a file of one long line costs no more than that.
    private static func endOfLine(in bytes: [UInt8], from start: Int) throws(PublicSuffixRefusal) -> Int {
        var end = start
        while end < bytes.count, bytes[end] != NameBytes.lineFeed {
            end += 1
            guard end - start <= PublicSuffixLimits.lineBytes else { throw .lineTooLong }
        }
        return end
    }

    /// What reading the lines in order has found so far.
    private struct Lines {
        var rules: [SuffixRule] = []
        var markersSeen = 0
        var count = 0

        /// Reads one line, without its line feed.
        mutating func read(_ line: ArraySlice<UInt8>) throws(PublicSuffixRefusal) {
            count += 1
            guard count <= PublicSuffixLimits.lines else { throw .tooManyLines }
            try SuffixListReader.checkBytes(line)
            // "Entire lines can also be commented using //" ("Entry Specification").
            if line.starts(with: [NameBytes.slash, NameBytes.slash]) {
                try readComment(line)
                return
            }
            // "Each line which is not entirely whitespace or begins with a comment contains a rule." A line that
            // starts with whitespace and has more on it would hold an empty rule, so it is refused.
            guard let first = line.first, line.contains(where: { !NameBytes.isWhitespace($0) }) else { return }
            guard !NameBytes.isWhitespace(first) else { throw .indentedLine }
            let section = try currentSection()
            guard rules.count < PublicSuffixLimits.rules else { throw .tooManyRules }
            // "Each line is only read up to the first whitespace" ("Entry Specification"): a space or a tab, the
            // only whitespace bytes the control-byte rule lets through.
            try rules.append(SuffixRuleParser.parse(line.prefix { !NameBytes.isWhitespace($0) }, section: section))
        }

        /// A comment that is a section marker moves on to the next section; the four come once each, in order.
        private mutating func readComment(_ line: ArraySlice<UInt8>) throws(PublicSuffixRefusal) {
            guard let marker = SuffixListReader.markers.firstIndex(where: { line.elementsEqual($0) }) else { return }
            guard marker == markersSeen else { throw .sectionMarkers }
            markersSeen += 1
        }

        /// The section a rule on this line is in: only between a section's begin and end markers.
        private func currentSection() throws(PublicSuffixRefusal) -> SuffixRule.Section {
            switch markersSeen {
            case 1: .icannDomains
            case 3: .privateDomains
            default: throw .ruleOutsideSection
            }
        }
    }

    /// Refuses a line with a control byte other than a tab, or that is not UTF-8.
    static func checkBytes(_ line: ArraySlice<UInt8>) throws(PublicSuffixRefusal) {
        var hasNonASCII = false
        for byte in line {
            if byte >= NameBytes.firstNonASCII {
                hasNonASCII = true
            } else if byte < NameBytes.space && byte != NameBytes.tab || byte == NameBytes.delete {
                throw .controlByte
            }
        }
        // The standard library's check refuses overlong forms, surrogates and code points past U+10FFFF.
        if hasNonASCII, String(validating: line, as: UTF8.self) == nil {
            throw .notUTF8
        }
    }
}
