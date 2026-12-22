// SPDX-License-Identifier: Apache-2.0

/// Reads filter text into tokens, one at a time as the parser asks, and reports the first fault it meets reading from
/// the left: a term past the limit at its start, a key's relation or quotes before its value, a star in plain text
/// before the text's length. A term put together wrongly gets the error it has once it is put together as the hint
/// says, or else that hint (`FilterJoinedTerm`). It reads each scalar a bounded number of times (once to find where a
/// token ends, once to read it, and once more at most when it looks past spaces after a key's colon, and again for the
/// one term an error is chosen for), so its work is linear in the text; it builds no pattern.
struct FilterLexer {
    /// The token before, for the checks that look one token back.
    private enum Previous {
        case none
        /// A bare word or a keyed term ending in a bare value; `key` when the word itself names a key, with or without
        /// a dash before it. It starts after the dash.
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
    private var terms = 0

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
            try countTerm(start ..< quotedExtent(from: start))
            let value = try quoted(from: start)
            guard !value.isEmpty else { throw FilterError(.emptyValue, start ..< index) }
            previous = .quoted(end: index)
            return FilterToken(kind: .quoted(value), range: start ..< index)
        default:
            guard !FilterScalars.isHidden(scalar) else {
                throw FilterError(.hiddenCharacter(scalar), start ..< start + 1)
            }
            guard !FilterScalars.isReserved(scalar) else { throw reservedError(scalar, at: start) }
            guard !FilterScalars.isCombiningMark(scalar) else {
                throw FilterError(.markWithoutBase(scalar), start ..< start + 1)
            }
            return try word(from: start)
        }
    }

    /// Counts a term that starts here, refusing the one past `FilterLimits.terms` before anything in it is read.
    private mutating func countTerm(_ range: Range<Int>) throws(FilterError) {
        guard terms < FilterLimits.terms else { throw FilterError(.tooManyTerms, range) }
        terms += 1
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

    /// A reserved character where a token would start. After a word that names a key, `=` stands where the colon
    /// goes, and `<` or `>` is a comparison written without the colon.
    private func reservedError(_ scalar: Unicode.Scalar, at start: Int) -> FilterError {
        guard case let .word(key?, keyStart, keyEnd) = previous, "=<>".unicodeScalars.contains(scalar) else {
            return FilterError(.reserved(scalar), start ..< start + 1)
        }
        return joinedError(key, at: keyStart ..< keyEnd)
    }

    /// The error for a term whose parts are written apart, or with `=` for the colon: what is wrong with it once they
    /// are written together, or else how they are written.
    private func joinedError(_ key: FilterKey, at range: Range<Int>) -> FilterError {
        FilterJoinedTerm(key, at: range, in: scalars).error(for: subject)
    }

    /// The error the term at `position` has, read alone up to its end and the character right after it, or `nil`. For
    /// choosing the error of text that is refused already. The text it is asked about is read as a filter's first
    /// term, so no limit of terms and nothing before it counts.
    func refusal(ofTermAt position: Int) -> FilterError? {
        var lexer = FilterLexer(scalars, subject: subject)
        lexer.index = position
        do throws(FilterError) {
            if case let .keyed(token) = try lexer.next()?.kind {
                _ = try FilterValueReader.term(token, subject: subject)
            }
            // Right after a term, anything but a separator or a parenthesis is refused, where it stands.
            if lexer.index < scalars.count, !FilterScalars.isSeparator(scalars[lexer.index]) {
                _ = try lexer.next()
            }
            return nil
        } catch {
            return error
        }
    }

    /// A bare word: plain text or a keyword, or a key and its value if a colon comes before the word ends. The word is
    /// found to its end first, so a key name is judged as one whatever its length.
    private mutating func word(from start: Int) throws(FilterError) -> FilterToken {
        var end = start
        while end < scalars.count, FilterScalars.isBare(scalars[end]), scalars[end] != ":" {
            end += 1
        }
        if end < scalars.count, scalars[end] == ":" {
            // After a word that names a key, a colon is that key's, standing apart from it (`sent :>1MB`). It starts
            // no term, since the key's word was counted.
            if end == start, case let .word(key?, keyStart, keyEnd) = previous {
                throw joinedError(key, at: keyStart ..< keyEnd)
            }
            try countTerm(start ..< keyedExtent(colon: end))
            return try keyed(from: start, colon: end)
        }
        let word = Array(scalars[start ..< end])
        if FilterKeyword(word: word) == nil {
            try countTerm(start ..< end)
            // A dash before a group or quotes is "not" as some search boxes write it.
            if word == ["-"], end < scalars.count, scalars[end] == "(" || scalars[end] == "\"" {
                throw dashError(at: start)
            }
            try checkPlainWord(from: start, to: end)
        }
        index = end
        // A key after a dash is that key all the same when its term is written apart (`-sent > 1MB`).
        let name = word.first == "-" ? word.dropFirst() : word[...]
        previous = .word(key: FilterKey(named: name), start: end - name.count, end: end)
        return FilterToken(kind: .word(word), range: start ..< end)
    }

    /// The error for a dash before a key, a group or quotes: what is wrong with the term after it, which "not" would
    /// not mend, or else the dash. A group is not looked into.
    private func dashError(at dash: Int) -> FilterError {
        if scalars[dash + 1] != "(", let error = refusal(ofTermAt: dash + 1) {
            return error
        }
        return FilterError(.dashForNot, dash ..< dash + 1)
    }

    /// Refuses a star in plain text, where it would only be a star, or plain text past the value limit, whichever
    /// comes first.
    private func checkPlainWord(from start: Int, to end: Int) throws(FilterError) {
        var bytes = 0
        for position in start ..< end {
            guard scalars[position] != "*" else { throw FilterError(.wildcardInPlainText, position ..< position + 1) }
            bytes += UTF8.width(scalars[position])
            guard bytes <= FilterLimits.valueBytes else { throw FilterError(.valueTooLong, start ..< position + 1) }
        }
    }

    /// A key, its colon, an optional relation and a value, with nothing between them. The key, then the relation,
    /// then whether the value may be quoted, are each checked before what follows them is read.
    private mutating func keyed(from start: Int, colon: Int) throws(FilterError) -> FilterToken {
        let key = try keyName(from: start, colon: colon)
        var position = colon + 1
        let relation = readRelation(at: &position)
        let relationRange = colon + 1 ..< position
        guard relation == .equal || key.isOrdered else { throw FilterError(.operatorNotAllowed(key), relationRange) }
        guard position < scalars.count else { throw FilterError(.missingValue(key), start ..< position) }
        let first = scalars[position]
        if first == "\"" {
            guard FilterValueReader.takesText(key) else {
                throw FilterError(.quotesNotAllowed(key), position ..< quotedExtent(from: position))
            }
            let value = try quoted(from: position)
            guard !value.isEmpty else { throw FilterError(.emptyValue, position ..< index) }
            previous = .quoted(end: index)
            let token = FilterKeyedToken(
                key: key, relation: relation, relationRange: relationRange,
                value: value, isQuoted: true, valueRange: position ..< index
            )
            return FilterToken(kind: .keyed(token), range: start ..< index)
        }
        if FilterScalars.isSeparator(first) {
            throw spaceError(key, at: start ..< colon, spaceAt: position, relation: relation)
        }
        try checkValueStart(first, key: key, keyStart: start, at: position)
        var end = position
        var size = FilterValueSize(start: position)
        while end < scalars.count, FilterScalars.isBare(scalars[end]) {
            if FilterScalars.isCombiningMark(scalars[end]), end == position || scalars[end - 1] == "*" {
                throw FilterError(.markWithoutBase(scalars[end]), end ..< end + 1)
            }
            try size.add(scalars[end], at: end)
            end += 1
        }
        if FilterAmount.unitApart(in: scalars, key: key, value: position ..< end) != nil {
            throw joinedError(key, at: start ..< colon)
        }
        index = end
        previous = .word(key: nil, start: start, end: end)
        let token = FilterKeyedToken(
            key: key, relation: relation, relationRange: relationRange,
            value: Array(scalars[position ..< end]), isQuoted: false, valueRange: position ..< end
        )
        return FilterToken(kind: .keyed(token), range: start ..< end)
    }
}

extension FilterLexer {
    /// The key before a colon: ASCII letters naming a key that belongs to the subject.
    private func keyName(from start: Int, colon: Int) throws(FilterError) -> FilterKey {
        let name = scalars[start ..< colon]
        guard !name.isEmpty else { throw FilterError(.notAKeyName, colon ..< colon + 1) }
        if name.first == "-", FilterKey(named: name.dropFirst()) != nil {
            throw dashError(at: start)
        }
        guard name.allSatisfy(FilterScalars.isASCIILetter) else { throw FilterError(.notAKeyName, start ..< colon) }
        guard let key = FilterKey(named: name) else {
            let suggestion = FilterKey.suggestion(for: name, subject: subject)
            throw FilterError(.unknownKey(suggestion: suggestion), start ..< colon)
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

    /// The error for a space right after a key's colon and any relation. With a relation before the space or after it,
    /// a comparison is written apart; otherwise the value is missing, whatever comes next.
    private func spaceError(
        _ key: FilterKey,
        at keyRange: Range<Int>,
        spaceAt position: Int,
        relation: FilterRelation
    ) -> FilterError {
        var next = position
        while next < scalars.count, FilterScalars.isSeparator(scalars[next]) {
            next += 1
        }
        let relationFollows = next < scalars.count && (scalars[next] == "<" || scalars[next] == ">")
        guard relation != .equal || relationFollows else {
            return FilterError(.missingValue(key), keyRange.lowerBound ..< position)
        }
        return joinedError(key, at: keyRange)
    }

    /// Refuses a bare value that would start with something no value starts with.
    private func checkValueStart(
        _ first: Unicode.Scalar,
        key: FilterKey,
        keyStart: Int,
        at position: Int
    ) throws(FilterError) {
        if first == "(" || first == ")" {
            throw FilterError(.missingValue(key), keyStart ..< position)
        }
        if FilterScalars.isHidden(first) {
            throw FilterError(.hiddenCharacter(first), position ..< position + 1)
        }
        if FilterScalars.isReserved(first) {
            throw FilterError(.reserved(first), position ..< position + 1)
        }
        if FilterScalars.isCombiningMark(first) {
            throw FilterError(.markWithoutBase(first), position ..< position + 1)
        }
    }

    /// Text in quotes starting at `open`, its escapes read, moving `index` past the closing quote.
    private mutating func quoted(from open: Int) throws(FilterError) -> [Unicode.Scalar] {
        var value: [Unicode.Scalar] = []
        var size = FilterValueSize(start: open)
        var position = open + 1
        // Whether the character before was written raw, so that a combining mark has a base of its own value.
        var afterRaw = false
        while position < scalars.count {
            if scalars[position] == "\"" {
                index = position + 1
                return value
            }
            let (read, next) = try character(at: position, open: open, afterRaw: afterRaw)
            try size.addQuoted(read, endingBefore: next)
            value.append(read)
            afterRaw = next == position + 1
            position = next
        }
        throw FilterError(.unclosedQuote, open ..< open + 1)
    }

    /// The character inside quotes at `position`, raw or escaped, and where the text after it starts.
    private func character(at position: Int, open: Int, afterRaw: Bool) throws(FilterError) -> (Unicode.Scalar, Int) {
        let scalar = scalars[position]
        if scalar == "\\" {
            return try FilterQuotedText.escape(in: scalars, at: position, open: open)
        }
        guard !FilterScalars.isHidden(scalar) else {
            throw FilterError(.hiddenCharacter(scalar), position ..< position + 1)
        }
        guard afterRaw || !FilterScalars.isCombiningMark(scalar) else {
            throw FilterError(.markWithoutBase(scalar), position ..< position + 1)
        }
        return (scalar, position + 1)
    }

    /// Where quoted text starting at `open` ends, checking nothing (`FilterQuotedText.extent`).
    private func quotedExtent(from open: Int) -> Int {
        FilterQuotedText.extent(in: scalars, from: open)
    }

    /// Where a keyed term whose colon is at `colon` ends, checking nothing: its relation, then quoted text or a bare
    /// run. For the position of a fault met at its start.
    private func keyedExtent(colon: Int) -> Int {
        var position = colon + 1
        while position < scalars.count, "<>=".unicodeScalars.contains(scalars[position]) {
            position += 1
        }
        if position < scalars.count, scalars[position] == "\"" {
            return quotedExtent(from: position)
        }
        while position < scalars.count, FilterScalars.isBare(scalars[position]) {
            position += 1
        }
        return position
    }
}
