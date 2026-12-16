// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// Writes a filter in its one form (filter-language.md §5): keys and words in lower case, `and` by adjacency, `or`
/// written, parentheses only where `not`, `and` and `or` need them, quoted text quoted with exactly the escapes it
/// needs, bare text bare, and numbers in their shortest exact form. Parsing what it writes gives the same filter.
enum FilterPrinter {
    static func text(_ root: FilterNode?) -> String {
        var text = ""
        if let root {
            write(root, into: &text)
        }
        return text
    }

    /// The filter text of one term.
    static func text(_ term: FilterTerm) -> String {
        var text = ""
        write(term, into: &text)
        return text
    }

    private static func write(_ node: FilterNode, into text: inout String) {
        switch node {
        case let .term(term):
            write(term, into: &text)
        case let .not(inner):
            text += "not "
            writeGrouped(inner, when: isAllOrAny(inner), into: &text)
        case let .all(parts):
            var previous = ""
            for (index, part) in parts.enumerated() {
                var written = ""
                writeGrouped(part, when: isAny(part), into: &written)
                if index > 0 {
                    let needsWord = besideRightToLeft(previous, written) || unitAfterNumber(previous, written)
                    text += needsWord ? " and " : " "
                }
                text += written
                previous = written
            }
        case let .any(parts):
            for (index, part) in parts.enumerated() {
                if index > 0 {
                    text += " or "
                }
                write(part, into: &text)
            }
        }
    }

    /// Whether the last scalar that sets a direction before a space, or the first after it, is right-to-left. Then a
    /// space alone between two parts of an `and` could be shown with the text on either side swapped, so the printer
    /// writes `and`, whose letters hold the order.
    private static func besideRightToLeft(_ before: String, _ after: String) -> Bool {
        let last = before.unicodeScalars.last(where: FilterScalars.setsDirection)
        let first = after.unicodeScalars.first(where: FilterScalars.setsDirection)
        return last.map(FilterScalars.isRightToLeft) == true || first.map(FilterScalars.isRightToLeft) == true
    }

    /// Whether the text before a space ends with a digit and the text after it starts with a word that is a size or
    /// duration unit. A space alone there would read as the number's unit written apart (`sent:999 b`), so the printer
    /// writes `and`.
    private static func unitAfterNumber(_ before: String, _ after: String) -> Bool {
        guard let last = before.unicodeScalars.last, FilterScalars.isASCIIDigit(last) else { return false }
        let word = after.unicodeScalars.prefix(while: FilterScalars.isBare)
        let units = FilterAmount.sizeUnits + FilterAmount.durationUnits
        return FilterAmount.unit(named: word, in: units) != nil
    }

    private static func writeGrouped(_ node: FilterNode, when grouped: Bool, into text: inout String) {
        if grouped {
            text += "("
        }
        write(node, into: &text)
        if grouped {
            text += ")"
        }
    }

    private static func isAny(_ node: FilterNode) -> Bool {
        switch node {
        case .any: true
        case .term, .not, .all: false
        }
    }

    private static func isAllOrAny(_ node: FilterNode) -> Bool {
        switch node {
        case .all, .any: true
        case .term, .not: false
        }
    }

    // One flat case for each kind of term.
    // swiftlint:disable:next cyclomatic_complexity
    private static func write(_ term: FilterTerm, into text: inout String) {
        switch term {
        case let .text(value): write(value, into: &text)
        case let .actor(value): keyed(.actor, value, into: &text)
        case let .process(value): keyed(.process, value, into: &text)
        case let .session(value): keyed(.session, value, into: &text)
        case let .rule(value): keyed(.rule, value, into: &text)
        case let .host(host): writeHost(host, into: &text)
        case let .address(prefix): text += "address:" + prefix.text
        case let .port(comparison): keyed(.port, comparison.relation, String(comparison.value), into: &text)
        case let .pid(number): text += "pid:" + String(number)
        case let .direction(direction): text += direction == .outbound ? "dir:out" : "dir:in"
        case let .protocol(name): text += "protocol:" + name.rawValue
        case let .tls(tls): writeTLS(tls, into: &text)
        case let .verdict(verdict): text += "verdict:" + verdict.rawValue
        case let .sent(size): keyed(.sent, size.relation, FilterAmount.sizeText(size.value), into: &text)
        case let .received(size): keyed(.received, size.relation, FilterAmount.sizeText(size.value), into: &text)
        case let .bytes(size): keyed(.bytes, size.relation, FilterAmount.sizeText(size.value), into: &text)
        case let .length(size): keyed(.length, size.relation, FilterAmount.sizeText(size.value), into: &text)
        case let .duration(time): keyed(.duration, time.relation, FilterAmount.durationText(time.value), into: &text)
        case let .has(key): text += "has:" + key.rawValue
        }
    }

    private static func keyed(_ key: FilterKey, _ relation: FilterRelation, _ value: String, into text: inout String) {
        text += key.rawValue + ":" + relation.rawValue + value
    }

    private static func keyed(_ key: FilterKey, _ value: FilterText, into text: inout String) {
        text += key.rawValue + ":"
        write(value, into: &text)
    }

    private static func writeHost(_ host: FilterHost, into text: inout String) {
        text += "host:"
        switch host {
        case let .name(name): text += name.untrusted
        case let .domain(name): text += "*." + name.untrusted
        case let .quoted(scalars): writeQuoted(scalars, into: &text)
        }
    }

    private static func writeTLS(_ tls: FilterTLS, into text: inout String) {
        switch tls {
        case .notUsed:
            text += "tls:none"
        case let .version(comparison):
            text += "tls:" + comparison.relation.rawValue + comparison.value.rawValue
        }
    }

    /// Exact text in quotes; folded text bare; a pattern bare, with a star between its parts.
    private static func write(_ value: FilterText, into text: inout String) {
        switch value {
        case let .exact(scalars):
            writeQuoted(scalars, into: &text)
        case let .folded(scalars):
            text.unicodeScalars.append(contentsOf: scalars)
        case let .pattern(parts):
            for (index, part) in parts.enumerated() {
                if index > 0 {
                    text += "*"
                }
                text.unicodeScalars.append(contentsOf: part)
            }
        }
    }

    /// Text in quotes: `"` as `\"`, `\` as `\\`, a hidden character, and a combining mark that does not follow a
    /// character written as itself, as `\u{…}` in upper-case hex with no leading zeros; any other character as itself.
    static func writeQuoted(_ scalars: [Unicode.Scalar], into text: inout String) {
        text += "\""
        var afterRaw = false
        for scalar in scalars {
            switch scalar {
            case "\"":
                text += "\\\""
                afterRaw = false
            case "\\":
                text += "\\\\"
                afterRaw = false
            default:
                if FilterScalars.isHidden(scalar) || !afterRaw && FilterScalars.isCombiningMark(scalar) {
                    text += "\\u{" + String(scalar.value, radix: 16, uppercase: true) + "}"
                    afterRaw = false
                } else {
                    text.unicodeScalars.append(scalar)
                    afterRaw = true
                }
            }
        }
        text += "\""
    }
}
