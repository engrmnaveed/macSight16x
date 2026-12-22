// SPDX-License-Identifier: Apache-2.0

/// A keyed term whose parts are written apart from each other, or with `=` for its colon (`sent > 1MB`, `host :x`,
/// `port=443`, `sent:1 MB`), and the same term written as the hint for that says: nothing between its parts, and a
/// colon after the key.
///
/// It is only made for text that is refused, to choose the error. When the term written that way would be refused too,
/// that refusal is the error, so that no one follows a hint into a second one (filter-language.md §7).
///
/// It reads the text from the key to the end of the term once. The term written together has no space outside quotes,
/// so reading it meets no part written apart, and never makes another of these.
struct FilterJoinedTerm {
    /// The colon as it was written.
    private enum Colon {
        /// Right after the key.
        case inPlace
        /// After a space, at this position.
        case apart(Int)
        /// One or more `=` in its place, the last ending here.
        case equals(end: Int)
        /// Not written: a relation comes after the key.
        case none
    }

    private let key: FilterKey
    /// The term written together.
    private var scalars: [Unicode.Scalar] = []
    /// Where each of `scalars` is in the text. A colon that was not written stands at the key's last letter.
    private var places: [Int] = []
    private var colon = Colon.none
    /// Whether the relation, if there is one, comes right after the colon, with no space inside it.
    private var isRelationTight = true
    /// Where the relation ends, or the colon when there is none.
    private var comparisonEnd: Int
    /// Where the value starts, when it comes right after what is before it.
    private var attachedValue: Int?
    private var unitEnd: Int?

    /// Reads the term whose key is written at `range`, from there on: the key, its colon or what stands for it, a
    /// relation, a value, and a unit written apart from its number.
    init(_ key: FilterKey, at range: Range<Int>, in text: [Unicode.Scalar]) {
        self.key = key
        comparisonEnd = range.upperBound
        for position in range {
            append(text[position], at: position)
        }
        let relation = readColon(after: range, in: text)
        let value = readRelation(from: relation, in: text)
        readValue(from: value, in: text)
    }

    private mutating func append(_ scalar: Unicode.Scalar, at place: Int) {
        scalars.append(scalar)
        places.append(place)
    }

    /// The first position from `position` on that holds no separator.
    private static func skipSeparators(from position: Int, in text: [Unicode.Scalar]) -> Int {
        var next = position
        while next < text.count, FilterScalars.isSeparator(text[next]) {
            next += 1
        }
        return next
    }

    /// Reads the colon, or each `=` in its place, and gives the position after it.
    private mutating func readColon(after key: Range<Int>, in text: [Unicode.Scalar]) -> Int {
        var next = Self.skipSeparators(from: key.upperBound, in: text)
        if next < text.count, text[next] == ":" {
            append(":", at: next)
            colon = next == key.upperBound ? .inPlace : .apart(next)
            comparisonEnd = next + 1
            return next + 1
        }
        append(":", at: key.upperBound - 1)
        while next < text.count, text[next] == "=" {
            places[places.count - 1] = next
            colon = .equals(end: next + 1)
            comparisonEnd = next + 1
            next = Self.skipSeparators(from: next + 1, in: text)
        }
        return comparisonEnd
    }

    /// Reads every `<`, `>` and `=` before the value, with or without spaces between them, and gives the position after
    /// the last. Whether they are one relation is for the lexer to say.
    private mutating func readRelation(from start: Int, in text: [Unicode.Scalar]) -> Int {
        var next = Self.skipSeparators(from: start, in: text)
        while next < text.count, "<>=".unicodeScalars.contains(text[next]) {
            isRelationTight = isRelationTight && next == comparisonEnd
            append(text[next], at: next)
            comparisonEnd = next + 1
            next = Self.skipSeparators(from: next + 1, in: text)
        }
        return comparisonEnd
    }

    /// Reads the value, a unit apart from it, and the character right after them, which is a fault of the same term
    /// unless it is a separator or a parenthesis.
    private mutating func readValue(from start: Int, in text: [Unicode.Scalar]) {
        let first = Self.skipSeparators(from: start, in: text)
        guard first < text.count else { return }
        if first == start {
            attachedValue = first
        } else if Self.hasItsOwnMeaning(at: first, in: text) {
            return
        }
        var end = Self.wordEnd(from: first, in: text)
        if text[first] == "\"" {
            end = FilterQuotedText.extent(in: text, from: first)
        }
        for position in first ..< end {
            append(text[position], at: position)
        }
        if let unitEnd = FilterAmount.unitApart(in: text, key: key, value: first ..< end) {
            for position in Self.skipSeparators(from: end, in: text) ..< unitEnd {
                append(text[position], at: position)
            }
            self.unitEnd = unitEnd
            end = unitEnd
        }
        if end < text.count, !FilterScalars.isSeparator(text[end]), text[end] != "(", text[end] != ")" {
            append(text[end], at: end)
        }
    }

    private static func wordEnd(from start: Int, in text: [Unicode.Scalar]) -> Int {
        var end = start
        while end < text.count, FilterScalars.isBare(text[end]) {
            end += 1
        }
        return end
    }

    /// Whether the word after a space is a keyword, or starts with a key and its colon: then it is not the value of the
    /// key before it, and that value is missing (`sent:> or x`).
    private static func hasItsOwnMeaning(at start: Int, in text: [Unicode.Scalar]) -> Bool {
        let word = text[start ..< wordEnd(from: start, in: text)]
        guard let colon = word.firstIndex(of: ":") else { return FilterKeyword(word: Array(word)) != nil }
        return FilterKey(named: word[..<colon]) != nil
    }
}

extension FilterJoinedTerm {
    /// The error for the text: the refusal of the term written together, where its parts are, or else how its parts are
    /// written.
    func error(for subject: FilterSubject) -> FilterError {
        guard let refusal = FilterLexer(scalars, subject: subject).refusal(ofTermAt: 0) else { return fault }
        var start = places[refusal.offset]
        let end = places[refusal.offset + refusal.length - 1] + 1
        if case .operatorNotAllowed = refusal.reason, !(isRelationTight && isColonInPlace) {
            start = places[0]
        }
        return FilterError(refusal.reason, start ..< end)
    }

    private var isColonInPlace: Bool {
        if case .inPlace = colon {
            return true
        }
        return false
    }

    /// How the parts of a term that would be a filter are written, the first from the left: the colon, then the
    /// relation and the value, then the unit. A colon standing apart is marked alone when it is all that is out of
    /// place. When more is, joining it would only bring the next refusal, so the whole term is marked.
    private var fault: FilterError {
        switch colon {
        case let .apart(position):
            let isRestTight = isRelationTight && attachedValue != nil && unitEnd == nil
            let termEnd = places[places.count - 1] + 1
            return FilterError(.looseComparison(key), isRestTight ? position ..< position + 1 : places[0] ..< termEnd)
        case let .equals(end):
            return FilterError(.equalsForColon(key), places[0] ..< end)
        case .inPlace, .none:
            if isColonInPlace, isRelationTight, let attachedValue, let unitEnd {
                return FilterError(.unitApart(key), attachedValue ..< unitEnd)
            }
            return FilterError(.looseComparison(key), places[0] ..< comparisonEnd)
        }
    }
}
