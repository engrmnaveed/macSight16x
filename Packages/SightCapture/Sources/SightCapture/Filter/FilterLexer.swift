// SPDX-License-Identifier: Apache-2.0

/// Reads filter text into tokens, one at a time as the parser asks, so a problem further right is never met before
/// one further left. It reads each scalar once, plus at most one look past a run of separators, so its work is linear
/// in the text; it builds no pattern.
struct FilterLexer {
    /// The token before, for the checks that look one token back.
    private enum Previous {
        case none
        /// A bare word or a keyed term ending in a bare value; `key` when the word itself names a key.
        case word(key: FilterKey?, start: Int, end: Int)
        /// Text or a value in quotes.
        case quoted(end: Int)
        /// A parenthesis.
        case parenthesis
    }

    private let scalars: [Unicode.Scalar]
    private let subject: FilterSubject
    private var index = 0
    private var previous = Previous.none

    init(_ scalars: [Unicode.Scalar], subject: FilterSubject) {
        self.scalars = scalars
        self.subject = subject
    }

    /// The next token, or `nil` at the end of the text.
    mutating func next() throws(FilterError) -> FilterToken? {
        while index < scalars.count, FilterScalars.isSeparator(scalars[index]) {
            index += 1
        }
        guard index < scalars.count else { return nil }
        let start = index
        let scalar = scalars[start]
        try checkJoin(scalar, at: start)
        switch scalar {
        case "(", ")":
            index += 1
            previous = .parenthesis
            return FilterToken(kind: scalar == "(" ? .open : .close, range: start ..< index)
        case "\"":
            let value = try quoted(from: start)
            guard !value.isEmpty else { throw FilterError(.emptyValue, start ..< index) }
            previous = .quoted(end: index)
            return FilterToken(kind: .quoted(value), range: start ..< index)
        default:
            guard !FilterScalars.isHidden(scalar) else {
                throw FilterError(.hiddenCharacter(scalar), start ..< start + 1)
            }
            guard !FilterScalars.isReserved(scalar) else { throw reservedError(scalar, at: start) }
            return try word(from: start)
        }
    }

    /// Refuses a quote straight after a word, and anything but a separator or a parenthesis straight after a quote.
    private func checkJoin(_ scalar: Unicode.Scalar, at start: Int) throws(FilterError) {
        switch previous {
        case let .word(_, _, end) where end == start && scalar == "\"":
            throw FilterError(.quoteInsideWord, start ..< start + 1)
        case let .quoted(end) where end == start && scalar != "(" && scalar != ")":
            let reason: FilterError.Reason = FilterScalars.isHidden(scalar) ? .hiddenCharacter(scalar) : .textAfterQuote
            throw FilterError(reason, start ..< start + 1)
        default:
            break
        }
    }

    /// A reserved character where a token would start. After a word that names a key, `<`, `>` and `=` are a
    /// comparison written without the colon or apart from it.
    private func reservedError(_ scalar: Unicode.Scalar, at start: Int) -> FilterError {
        if scalar == "<" || scalar == ">" || scalar == "=", case let .word(key?, wordStart, _) = previous {
            return FilterError(.looseComparison(key), wordStart ..< start + 1)
        }
        return FilterError(.reserved(scalar), start ..< start + 1)
    }

    /// A bare word: plain text or a keyword, or a key and its value if a colon comes before the word ends.
    private mutating func word(from start: Int) throws(FilterError) -> FilterToken {
        var end = start
        var size = ValueSize(start: start)
        while end < scalars.count, FilterScalars.isBare(scalars[end]) {
            if scalars[end] == ":" {
                return try keyed(from: start, colon: end)
            }
            try size.add(scalars[end], at: end)
            end += 1
        }
        index = end
        let word = Array(scalars[start ..< end])
        previous = .word(key: FilterKey(named: word), start: start, end: end)
        return FilterToken(kind: .word(word), range: start ..< end)
    }

    /// A key, its colon, an optional relation and a value, with nothing between them.
    private mutating func keyed(from start: Int, colon: Int) throws(FilterError) -> FilterToken {
        let key = try keyName(from: start, colon: colon)
        var position = colon + 1
        let relation = readRelation(at: &position)
        let relationRange = colon + 1 ..< position
        guard position < scalars.count else { throw FilterError(.missingValue(key), start ..< position) }
        let first = scalars[position]
        if first == "\"" {
            let value = try quoted(from: position)
            guard !value.isEmpty else { throw FilterError(.emptyValue, position ..< index) }
            previous = .quoted(end: index)
            let token = FilterKeyedToken(
                key: key, relation: relation, relationRange: relationRange,
                value: value, isQuoted: true, valueRange: position ..< index
            )
            return FilterToken(kind: .keyed(token), range: start ..< index)
        }
        try checkValueStart(first, key: key, keyStart: start, at: position, relation: relation)
        var end = position
        var size = ValueSize(start: position)
        while end < scalars.count, FilterScalars.isBare(scalars[end]) {
            try size.add(scalars[end], at: end)
            end += 1
        }
        index = end
        previous = .word(key: nil, start: start, end: end)
        let token = FilterKeyedToken(
            key: key, relation: relation, relationRange: relationRange,
            value: Array(scalars[position ..< end]), isQuoted: false, valueRange: position ..< end
        )
        return FilterToken(kind: .keyed(token), range: start ..< end)
    }

    /// The key before a colon: ASCII letters naming a key that belongs to the subject.
    private func keyName(from start: Int, colon: Int) throws(FilterError) -> FilterKey {
        let name = scalars[start ..< colon]
        guard !name.isEmpty else { throw FilterError(.notAKeyName, colon ..< colon + 1) }
        if name.first == "-", FilterKey(named: name.dropFirst()) != nil {
            throw FilterError(.dashForNot, start ..< start + 1)
        }
        guard name.allSatisfy(FilterScalars.isASCIILetter) else { throw FilterError(.notAKeyName, start ..< colon) }
        guard let key = FilterKey(named: name) else {
            throw FilterError(.unknownKey(suggestion: FilterKey.suggestion(for: name)), start ..< colon)
        }
        guard key.subjects.contains(subject) else { throw FilterError(.keyNotForSubject(key), start ..< colon) }
        return key
    }

    /// The relation written at `position`, if any, moving past it.
    private func readRelation(at position: inout Int) -> FilterRelation {
        guard position < scalars.count, scalars[position] == "<" || scalars[position] == ">" else { return .equal }
        let isLess = scalars[position] == "<"
        position += 1
        guard position < scalars.count, scalars[position] == "=" else { return isLess ? .less : .greater }
        position += 1
        return isLess ? .lessOrEqual : .greaterOrEqual
    }

    /// Refuses a bare value that would start with something no value starts with.
    private func checkValueStart(
        _ first: Unicode.Scalar,
        key: FilterKey,
        keyStart: Int,
        at position: Int,
        relation: FilterRelation
    ) throws(FilterError) {
        if FilterScalars.isSeparator(first) {
            var next = position
            while next < scalars.count, FilterScalars.isSeparator(scalars[next]) {
                next += 1
            }
            let comparisonFollows = next < scalars.count && (scalars[next] == "<" || scalars[next] == ">")
            let reason: FilterError.Reason = relation != .equal || comparisonFollows
                ? .looseComparison(key) : .missingValue(key)
            throw FilterError(reason, keyStart ..< position)
        }
        if first == "(" || first == ")" {
            throw FilterError(.missingValue(key), keyStart ..< position)
        }
        if FilterScalars.isHidden(first) {
            throw FilterError(.hiddenCharacter(first), position ..< position + 1)
        }
        if FilterScalars.isReserved(first) {
            throw FilterError(.reserved(first), position ..< position + 1)
        }
    }

    /// Text in quotes starting at `open`, its escapes read, moving `index` past the closing quote.
    private mutating func quoted(from open: Int) throws(FilterError) -> [Unicode.Scalar] {
        var value: [Unicode.Scalar] = []
        var size = ValueSize(start: open)
        var position = open + 1
        while position < scalars.count {
            if scalars[position] == "\"" {
                index = position + 1
                return value
            }
            let (read, next) = try character(at: position, open: open)
            try size.addQuoted(read, endingBefore: next)
            value.append(read)
            position = next
        }
        throw FilterError(.unclosedQuote, open ..< open + 1)
    }

    /// The character inside quotes at `position`, raw or escaped, and where the text after it starts.
    private func character(at position: Int, open: Int) throws(FilterError) -> (Unicode.Scalar, Int) {
        let scalar = scalars[position]
        if scalar == "\\" {
            return try escape(at: position, open: open)
        }
        guard !FilterScalars.isHidden(scalar) else {
            throw FilterError(.hiddenCharacter(scalar), position ..< position + 1)
        }
        return (scalar, position + 1)
    }

    /// The escape at `position`, a backslash inside quotes, and where the text after it starts.
    private func escape(at position: Int, open: Int) throws(FilterError) -> (Unicode.Scalar, Int) {
        guard position + 1 < scalars.count else { throw FilterError(.unclosedQuote, open ..< open + 1) }
        switch scalars[position + 1] {
        case "\"", "\\":
            return (scalars[position + 1], position + 2)
        case "u":
            return try scalarEscape(at: position)
        default:
            throw FilterError(.unknownEscape, position ..< position + 2)
        }
    }

    /// `\u{` one to six hex digits `}`, naming a Unicode scalar value: not a surrogate, at most U+10FFFF.
    private func scalarEscape(at backslash: Int) throws(FilterError) -> (Unicode.Scalar, Int) {
        var position = backslash + 2
        guard position < scalars.count, scalars[position] == "{" else {
            throw FilterError(.badScalarEscape, backslash ..< min(position + 1, scalars.count))
        }
        position += 1
        var value: UInt32 = 0
        var digits = 0
        while position < scalars.count {
            let scalar = scalars[position]
            if scalar == "}" {
                guard digits > 0, let read = Unicode.Scalar(value) else { break }
                return (read, position + 1)
            }
            guard digits < 6, let digit = FilterScalars.hexValue(scalar) else { break }
            value = value << 4 | digit
            digits += 1
            position += 1
        }
        throw FilterError(.badScalarEscape, backslash ..< min(position + 1, scalars.count))
    }
}

/// The bytes and stars of one value so far, refused as soon as either passes its limit.
private struct ValueSize {
    /// Where the value starts, its opening quote when it has one.
    let start: Int
    var bytes = 0
    var stars = 0

    /// Counts one scalar of a bare value, at `position`.
    mutating func add(_ scalar: Unicode.Scalar, at position: Int) throws(FilterError) {
        bytes += UTF8.width(scalar)
        guard bytes <= FilterLimits.valueBytes else { throw FilterError(.valueTooLong, start ..< position + 1) }
        if scalar == "*" {
            stars += 1
            guard stars <= FilterLimits.stars else { throw FilterError(.tooManyStars, position ..< position + 1) }
        }
    }

    /// Counts one scalar of a quoted value, read from text that ends before `end`. A star in quotes is a star.
    mutating func addQuoted(_ scalar: Unicode.Scalar, endingBefore end: Int) throws(FilterError) {
        bytes += UTF8.width(scalar)
        guard bytes <= FilterLimits.valueBytes else { throw FilterError(.valueTooLong, start ..< end) }
    }
}
