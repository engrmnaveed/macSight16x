// SPDX-License-Identifier: Apache-2.0

/// Recursive descent over the lexer's tokens with one token of lookahead and no backtracking (filter-language.md §3):
///
///     filter   = [ or ]
///     or       = and { "or" and }
///     and      = unary { [ "and" ] unary }
///     unary    = "not" unary | primary
///     primary  = "(" or ")" | term
///
/// Each `(` and each `not` is a level, refused past `FilterLimits.depth` before it is read, so the recursion is never
/// deeper than that many levels of four calls. Each token is read once, so the work is linear in the text.
struct FilterParser {
    private var lexer: FilterLexer
    private let subject: FilterSubject
    private var lookahead: FilterToken?
    private var hasLookahead = false
    /// Where each term taken stands, in the order they are written.
    private var terms: [Range<Int>] = []

    /// Parses filter text: the text limit first, then the tokens from the left, then the written form's length.
    static func parse(_ text: String, for subject: FilterSubject) throws(FilterError) -> Filter {
        try read(text, for: subject).filter
    }

    /// Parses filter text, and says where each of its terms stands, in scalars from its start.
    static func read(
        _ text: String,
        for subject: FilterSubject
    ) throws(FilterError) -> (filter: Filter, terms: [Range<Int>]) {
        if text.utf8.count > FilterLimits.textBytes {
            let offset = firstScalarPastLimit(text)
            throw FilterError(.tooLong, offset ..< offset + 1)
        }
        let scalars = Array(text.unicodeScalars)
        var parser = FilterParser(lexer: FilterLexer(scalars, subject: subject), subject: subject)
        let filter = try Filter(subject: subject, root: parser.filter())
        // A few forms are written longer than they can be typed, so text just within the limit could print over it
        // and not read back. Such text is refused.
        guard filter.text.utf8.count <= FilterLimits.textBytes else {
            throw FilterError(.tooLong, 0 ..< scalars.count)
        }
        return (filter, parser.terms)
    }

    /// The offset in scalars of the first scalar that ends past the text limit. Reads no further than the limit.
    private static func firstScalarPastLimit(_ text: String) -> Int {
        var bytes = 0
        var offset = 0
        for scalar in text.unicodeScalars {
            bytes += UTF8.width(scalar)
            if bytes > FilterLimits.textBytes {
                break
            }
            offset += 1
        }
        return offset
    }

    private init(lexer: FilterLexer, subject: FilterSubject) {
        self.lexer = lexer
        self.subject = subject
    }

    private mutating func peek() throws(FilterError) -> FilterToken? {
        if !hasLookahead {
            lookahead = try lexer.next()
            hasLookahead = true
        }
        return lookahead
    }

    private mutating func take() throws(FilterError) {
        _ = try peek()
        hasLookahead = false
    }

    private mutating func filter() throws(FilterError) -> FilterNode? {
        guard let first = try peek() else { return nil }
        let node = try disjunction(from: first, depth: 0)
        // A disjunction ends at the end of the text or at a `)`, which has no `(` here.
        if let extra = try peek() {
            throw FilterError(.unmatchedParenthesis, extra.range)
        }
        return node
    }

    /// `or` and its parts, from `first`, the token just peeked.
    private mutating func disjunction(from first: FilterToken, depth: Int) throws(FilterError) -> FilterNode {
        var parts: [FilterNode] = []
        try Self.join(conjunction(from: first, depth: depth), into: &parts, or: true)
        while let token = try peek(), keyword(token) == .or {
            try take()
            let next = try operand(after: token, .or)
            try Self.join(conjunction(from: next, depth: depth), into: &parts, or: true)
        }
        return parts.count == 1 ? parts[0] : .any(parts)
    }

    /// `and`, written or by adjacency, and its parts, from `first`, the token just peeked.
    private mutating func conjunction(from first: FilterToken, depth: Int) throws(FilterError) -> FilterNode {
        var parts: [FilterNode] = []
        try Self.join(unary(from: first, depth: depth), into: &parts, or: false)
        while let token = try peek() {
            let next: FilterToken
            if keyword(token) == .and {
                try take()
                next = try operand(after: token, .and)
            } else if startsOperand(token) {
                next = token
            } else {
                break
            }
            try Self.join(unary(from: next, depth: depth), into: &parts, or: false)
        }
        return parts.count == 1 ? parts[0] : .all(parts)
    }

    /// `not` and what it applies to, or a primary, from `token`, the token just peeked.
    private mutating func unary(from token: FilterToken, depth: Int) throws(FilterError) -> FilterNode {
        guard keyword(token) == .not else { return try primary(from: token, depth: depth) }
        guard depth < FilterLimits.depth else { throw FilterError(.tooDeep, token.range) }
        try take()
        let next = try operand(after: token, .not)
        return try .not(unary(from: next, depth: depth + 1))
    }

    /// A parenthesized filter or a term, from `token`, the token just peeked.
    private mutating func primary(from token: FilterToken, depth: Int) throws(FilterError) -> FilterNode {
        switch token.kind {
        case .open:
            guard depth < FilterLimits.depth else { throw FilterError(.tooDeep, token.range) }
            try take()
            guard let next = try peek() else { throw FilterError(.unclosedParenthesis, token.range) }
            if case .close = next.kind {
                throw FilterError(.emptyParentheses, token.range.lowerBound ..< next.range.upperBound)
            }
            let inner = try disjunction(from: next, depth: depth + 1)
            guard let close = try peek(), case .close = close.kind else {
                throw FilterError(.unclosedParenthesis, token.range)
            }
            try take()
            return inner
        case .close:
            throw FilterError(.unmatchedParenthesis, token.range)
        case .word, .quoted, .keyed:
            if let word = keyword(token) {
                // `not` is read by `unary`, so this is `and` or `or` with nothing before it.
                throw FilterError(.nothingBefore(word), token.range)
            }
            // The lexer has counted the term against the limit where it started.
            try take()
            terms.append(token.range)
            return try .term(term(token))
        }
    }

    /// The term a token is. The lexer has refused a star in plain text; `primary` reads parentheses itself.
    private func term(_ token: FilterToken) throws(FilterError) -> FilterTerm {
        switch token.kind {
        case let .word(word): .text(.folded(word))
        case let .quoted(text): .text(.exact(text))
        case let .keyed(keyed): try FilterValueReader.term(keyed, subject: subject)
        case .open, .close: throw FilterError(.unmatchedParenthesis, token.range)
        }
    }

    /// The token after `word` if it can start what `word` needs after it, else the error that nothing does.
    private mutating func operand(
        after word: FilterToken,
        _ keyword: FilterKeyword
    ) throws(FilterError) -> FilterToken {
        guard let next = try peek(), startsOperand(next) else {
            throw FilterError(.nothingAfter(keyword), word.range)
        }
        return next
    }

    /// Whether a token can start a part of `and`: anything but `)`, `and` and `or`.
    private func startsOperand(_ token: FilterToken) -> Bool {
        if case .close = token.kind {
            return false
        }
        let word = keyword(token)
        return word != .and && word != .or
    }

    private func keyword(_ token: FilterToken) -> FilterKeyword? {
        guard case let .word(word) = token.kind else { return nil }
        return FilterKeyword(word: word)
    }

    /// Adds a part to an `and` or an `or`, taking in the parts of one of the same kind.
    private static func join(_ part: FilterNode, into parts: inout [FilterNode], or isOr: Bool) {
        switch part {
        case let .any(inner) where isOr: parts += inner
        case let .all(inner) where !isOr: parts += inner
        default: parts.append(part)
        }
    }
}
