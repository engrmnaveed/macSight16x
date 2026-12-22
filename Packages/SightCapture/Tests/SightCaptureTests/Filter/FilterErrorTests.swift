// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import SightNet
import Testing

/// Every error, with where it is: an offset and a length in Unicode scalars, the leftmost thing wrong.
struct FilterErrorTests {
    struct Row: CustomTestStringConvertible, Sendable {
        let input: String
        let subject: FilterSubject
        let reason: FilterError.Reason
        let offset: Int
        let length: Int

        init(
            _ input: String,
            _ reason: FilterError.Reason,
            at offset: Int,
            _ length: Int,
            for subject: FilterSubject = .connections
        ) {
            self.input = input
            self.subject = subject
            self.reason = reason
            self.offset = offset
            self.length = length
        }

        var testDescription: String {
            input.debugDescription
        }
    }

    static let rows: [Row] = [
        // Quotes and escapes.
        Row("\"abc", .unclosedQuote, at: 0, 1),
        Row("actor:\"abc", .unclosedQuote, at: 6, 1),
        Row("\"abc\\", .unclosedQuote, at: 0, 1),
        Row("\"a\\qb\"", .unknownEscape, at: 2, 2),
        Row("\"a\\'\"", .unknownEscape, at: 2, 2),
        Row("\"\\u{}\"", .badScalarEscape, at: 1, 4),
        Row("\"\\u{110000}\"", .badScalarEscape, at: 1, 10),
        Row("\"\\u{D800}\"", .badScalarEscape, at: 1, 8),
        Row("\"\\u{DFFF}\"", .badScalarEscape, at: 1, 8),
        Row("\"\\u{1234567}\"", .badScalarEscape, at: 1, 10),
        Row("\"\\u12\"", .badScalarEscape, at: 1, 3),
        Row("\"\\u{12\"", .badScalarEscape, at: 1, 6),
        Row("\"\\u{zz}\"", .badScalarEscape, at: 1, 4),
        Row("\"\\u", .badScalarEscape, at: 1, 2),
        Row("\"\\u{", .badScalarEscape, at: 1, 3),
        Row("\"\"", .emptyValue, at: 0, 2),
        Row("actor:\"\"", .emptyValue, at: 6, 2),
        Row("host:\"\"", .emptyValue, at: 5, 2),
        Row("actor:x\"y\"", .quoteInsideWord, at: 7, 1),
        Row("ab\"c\"", .quoteInsideWord, at: 2, 1),
        Row("\"a\"b", .textAfterQuote, at: 3, 1),
        Row("actor:\"a\"b", .textAfterQuote, at: 9, 1),
        Row("\"a\":", .textAfterQuote, at: 3, 1),
        Row("\"a\"\"b\"", .textAfterQuote, at: 3, 1),
        Row("actor:\"say \"\"hi\"\"\"", .textAfterQuote, at: 12, 1),
        // Characters that cannot be seen, raw: refused inside quotes and out, with the character.
        Row("\"a\u{200B}\"", .hiddenCharacter("\u{200B}"), at: 2, 1),
        Row("a\u{202E}b", .hiddenCharacter("\u{202E}"), at: 1, 1),
        Row("\"tab\tx\"", .hiddenCharacter("\t"), at: 4, 1),
        Row("\"line\nx\"", .hiddenCharacter("\n"), at: 5, 1),
        Row("a\u{A0}b", .hiddenCharacter("\u{A0}"), at: 1, 1),
        Row("\u{FEFF}a", .hiddenCharacter("\u{FEFF}"), at: 0, 1),
        Row("actor:\"x\u{2066}\"", .hiddenCharacter("\u{2066}"), at: 8, 1),
        Row("host:a\u{0}", .hiddenCharacter("\u{0}"), at: 6, 1),
        Row("\"\u{2800}\"", .hiddenCharacter("\u{2800}"), at: 1, 1),
        Row("\"\u{E0041}\"", .hiddenCharacter("\u{E0041}"), at: 1, 1),
        Row("\"\u{FFF9}\"", .hiddenCharacter("\u{FFF9}"), at: 1, 1),
        Row("\"a\u{FE0F}\"", .hiddenCharacter("\u{FE0F}"), at: 2, 1),
        Row("\"\u{1D159}\"", .hiddenCharacter("\u{1D159}"), at: 1, 1),
        Row("\"\u{16FE4}\"", .hiddenCharacter("\u{16FE4}"), at: 1, 1),
        Row("a\u{FFFC}", .hiddenCharacter("\u{FFFC}"), at: 1, 1),
        // A combining mark with no character of its own value before it draws on the space, quote, colon, star or
        // escape before it, so it is refused raw.
        Row("\"\u{301}a\"", .markWithoutBase("\u{301}"), at: 1, 1),
        Row("\u{301}a", .markWithoutBase("\u{301}"), at: 0, 1),
        Row("a \u{20DD}b", .markWithoutBase("\u{20DD}"), at: 2, 1),
        Row("actor:\u{301}a", .markWithoutBase("\u{301}"), at: 6, 1),
        Row("port:>\u{301}1", .markWithoutBase("\u{301}"), at: 6, 1),
        Row("actor:a*\u{301}b", .markWithoutBase("\u{301}"), at: 8, 1),
        Row("\"\\u{200B}\u{301}\"", .markWithoutBase("\u{301}"), at: 9, 1),
        Row("\"\\\"\u{903}\"", .markWithoutBase("\u{903}"), at: 3, 1),
        Row("(\u{301}a)", .markWithoutBase("\u{301}"), at: 1, 1),
        // Characters that are syntax elsewhere.
        Row("a & b", .reserved("&"), at: 2, 1),
        Row("a || b", .reserved("|"), at: 2, 1),
        Row("!a", .reserved("!"), at: 0, 1),
        Row("a,b", .reserved(","), at: 1, 1),
        Row("a\\b", .reserved("\\"), at: 1, 1),
        Row("=a", .reserved("="), at: 0, 1),
        Row("a > b", .reserved(">"), at: 2, 1),
        Row("port:=443", .reserved("="), at: 5, 1),
        Row("host:&", .reserved("&"), at: 5, 1),
        // Keys.
        Row("verison:1.3", .unknownKey(suggestion: .tls), at: 0, 7),
        Row("version:1.3", .unknownKey(suggestion: .tls), at: 0, 7),
        Row("hots:x", .unknownKey(suggestion: .host), at: 0, 4),
        Row("prot:1", .unknownKey(suggestion: .port), at: 0, 4),
        Row("foo:x", .unknownKey(suggestion: nil), at: 0, 3),
        Row("http://x", .unknownKey(suggestion: nil), at: 0, 4),
        Row("c++:x", .notAKeyName, at: 0, 3),
        Row(":x", .notAKeyName, at: 0, 1),
        Row("::1", .notAKeyName, at: 0, 1),
        Row("\u{E9}t\u{E9}:x", .notAKeyName, at: 0, 3),
        Row("-host:x", .dashForNot, at: 0, 1),
        Row("verdict:new", .keyNotForSubject(.verdict), at: 0, 7, for: .packets),
        Row("sent:>1MB", .keyNotForSubject(.sent), at: 0, 4, for: .packets),
        Row("tls:1.3", .keyNotForSubject(.tls), at: 0, 3, for: .packets),
        Row("rule:x", .keyNotForSubject(.rule), at: 0, 4, for: .packets),
        Row("length:>1", .keyNotForSubject(.length), at: 0, 6),
        Row("has:verdict", .keyNotForSubject(.verdict), at: 4, 7, for: .packets),
        Row("has:length", .keyNotForSubject(.length), at: 4, 6),
        // Values that are missing, or written apart from their key.
        Row("host:", .missingValue(.host), at: 0, 5),
        Row("host: x", .missingValue(.host), at: 0, 5),
        Row("(host:)", .missingValue(.host), at: 1, 5),
        Row("sent:> 1MB", .looseComparison(.sent), at: 0, 6),
        Row("sent:>", .missingValue(.sent), at: 0, 6),
        Row("sent: >1MB", .looseComparison(.sent), at: 0, 7),
        Row("sent: >=1MB", .looseComparison(.sent), at: 0, 8),
        Row("sent > 100KB", .looseComparison(.sent), at: 0, 6),
        Row("sent >= 100KB", .looseComparison(.sent), at: 0, 7),
        Row("sent :>1MB", .looseComparison(.sent), at: 5, 1),
        Row("sent : 1MB", .looseComparison(.sent), at: 0, 10),
        Row("actor > x", .operatorNotAllowed(.actor), at: 0, 7),
        Row("host<a", .operatorNotAllowed(.host), at: 0, 5),
        Row("host=github.com", .equalsForColon(.host), at: 0, 5),
        // A size or duration with a space before its unit would read as a number and a plain word.
        Row("sent:>1 MB", .unitApart(.sent), at: 6, 4),
        Row("sent:1 mb", .unitApart(.sent), at: 5, 4),
        Row("sent:1.5 KB", .unitApart(.sent), at: 5, 6),
        Row("duration:>5 s", .unitApart(.duration), at: 10, 3),
        Row("duration:2\tmin", .unitApart(.duration), at: 9, 5),
        Row("length:64 b", .unitApart(.length), at: 7, 4, for: .packets),
        // A dash before a group or quotes, as some search boxes write "not".
        Row("-(a or b)", .dashForNot, at: 0, 1),
        Row("x -\"a\"", .dashForNot, at: 2, 1),
        // A key name of any length is judged as one.
        Row(String(repeating: "a", count: 5000) + ":x", .unknownKey(suggestion: nil), at: 0, 5000),
        Row(String(repeating: "\u{E9}", count: 3000) + ":x", .notAKeyName, at: 0, 3000),
        Row("address:1.2.3.4:", .badValue(.address), at: 8, 8),
        Row("actor:x and sent > 100KB", .looseComparison(.sent), at: 12, 6),
        Row("bytes>1MB", .looseComparison(.bytes), at: 0, 6),
        Row("port=443", .equalsForColon(.port), at: 0, 5),
        Row("PORT = 443", .equalsForColon(.port), at: 0, 6),
        // Relations and quotes where a key does not take them.
        Row("host:>a", .operatorNotAllowed(.host), at: 5, 1),
        Row("actor:<x", .operatorNotAllowed(.actor), at: 6, 1),
        Row("dir:>=out", .operatorNotAllowed(.dir), at: 4, 2),
        Row("pid:>1", .operatorNotAllowed(.pid), at: 4, 1),
        Row("tls:>none", .operatorNotAllowed(.tls), at: 4, 1),
        Row("has:>host", .operatorNotAllowed(.has), at: 4, 1),
        Row("port:\"443\"", .quotesNotAllowed(.port), at: 5, 5),
        Row("verdict:\"in scope\"", .quotesNotAllowed(.verdict), at: 8, 10),
        Row("address:\"::1\"", .quotesNotAllowed(.address), at: 8, 5),
        Row("sent:\"1MB\"", .quotesNotAllowed(.sent), at: 5, 5),
        // Wildcards.
        Row("host:*", .wildcardAlone(.host), at: 5, 1),
        Row("actor:*", .wildcardAlone(.actor), at: 6, 1),
        Row("actor:***", .wildcardAlone(.actor), at: 6, 3),
        Row("port:*", .wildcardAlone(.port), at: 5, 1),
        Row("a b*", .wildcardInPlainText, at: 3, 1),
        Row("*", .wildcardInPlainText, at: 0, 1),
        Row("host:git*.com", .badValue(.host), at: 5, 8),
        Row("host:*.", .badValue(.host), at: 5, 2),
        Row("host:*.*.com", .badValue(.host), at: 5, 7),
        // Values a key cannot read.
        Row("host:a..b", .badValue(.host), at: 5, 4),
        Row("host:github.com:443", .badValue(.host), at: 5, 14),
        Row("host:203.0.113.7", .looksLikeAddress, at: 5, 11),
        Row("host:2001:db8::1", .looksLikeAddress, at: 5, 11),
        Row("host:203.0.113.0/24", .looksLikeAddress, at: 5, 14),
        Row("address:203.0.113.7:443", .addressWithPort, at: 8, 15),
        Row(
            "address:203.0.113.7/24",
            .bitsPastPrefix(try! AddressPrefix(text: "203.0.113.0/24")),
            at: 8,
            14
        ),
        Row("address:[::1]", .badValue(.address), at: 8, 5),
        Row("address:fe80::1%en0", .badValue(.address), at: 8, 11),
        Row("address:203.0.113.07", .badValue(.address), at: 8, 12),
        Row("address:github.com", .badValue(.address), at: 8, 10),
        Row("port:65536", .outOfRange(.port), at: 5, 5),
        Row("port:99999999999999999999999", .outOfRange(.port), at: 5, 23),
        Row("port:-1", .badValue(.port), at: 5, 2),
        Row("port:4a", .badValue(.port), at: 5, 2),
        Row("port:0x1BB", .badValue(.port), at: 5, 5),
        Row("port:443.0", .badValue(.port), at: 5, 5),
        Row("port:>x", .badValue(.port), at: 6, 1),
        Row("pid:0", .outOfRange(.pid), at: 4, 1),
        Row("pid:2147483648", .outOfRange(.pid), at: 4, 10),
        Row("pid:abc", .badValue(.pid), at: 4, 3),
        Row("sent:1.5", .badValue(.sent), at: 5, 3),
        Row("sent:1.5B", .badValue(.sent), at: 5, 4),
        Row("sent:1.2345KB", .badValue(.sent), at: 5, 8),
        Row("sent:1.KB", .badValue(.sent), at: 5, 4),
        Row("sent:.5KB", .badValue(.sent), at: 5, 4),
        Row("sent:1KiB", .badValue(.sent), at: 5, 4),
        Row("sent:1MB2", .badValue(.sent), at: 5, 4),
        Row("sent:18446744073709551616", .outOfRange(.sent), at: 5, 20),
        Row("sent:18446745TB", .outOfRange(.sent), at: 5, 10),
        Row("received:-5", .badValue(.received), at: 9, 2),
        Row("length:1.5", .badValue(.length), at: 7, 3, for: .packets),
        Row("duration:5", .missingUnit, at: 9, 1),
        Row("duration:1.0005s", .badValue(.duration), at: 9, 7),
        Row("duration:1.5ms", .badValue(.duration), at: 9, 5),
        Row("duration:5sec", .badValue(.duration), at: 9, 4),
        Row("duration:213503982335d", .outOfRange(.duration), at: 9, 13),
        Row("tls:1.4", .badValue(.tls), at: 4, 3),
        Row("tls:1", .badValue(.tls), at: 4, 1),
        Row("verdict:maybe", .badValue(.verdict), at: 8, 5),
        Row("verdict:in_scope", .badValue(.verdict), at: 8, 8),
        Row("protocol:ftp", .badValue(.protocol), at: 9, 3),
        Row("dir:both", .badValue(.dir), at: 4, 4),
        Row("has:has", .badValue(.has), at: 4, 3),
        Row("has:nothing", .badValue(.has), at: 4, 7),
        Row("has:*", .badValue(.has), at: 4, 1),
        // Keywords and parentheses.
        Row("or a", .nothingBefore(.or), at: 0, 2),
        Row("and a", .nothingBefore(.and), at: 0, 3),
        Row("(or a)", .nothingBefore(.or), at: 1, 2),
        Row("a or", .nothingAfter(.or), at: 2, 2),
        Row("a and", .nothingAfter(.and), at: 2, 3),
        Row("a or or b", .nothingAfter(.or), at: 2, 2),
        Row("a and or b", .nothingAfter(.and), at: 2, 3),
        Row("not", .nothingAfter(.not), at: 0, 3),
        Row("a not", .nothingAfter(.not), at: 2, 3),
        Row("not)", .nothingAfter(.not), at: 0, 3),
        Row("not or a", .nothingAfter(.not), at: 0, 3),
        Row("(a", .unclosedParenthesis, at: 0, 1),
        Row("((a)", .unclosedParenthesis, at: 0, 1),
        Row("a)", .unmatchedParenthesis, at: 1, 1),
        Row(")", .unmatchedParenthesis, at: 0, 1),
        Row("(a))", .unmatchedParenthesis, at: 3, 1),
        Row("()", .emptyParentheses, at: 0, 2),
        Row("( )", .emptyParentheses, at: 0, 3),
        Row("a (\t) b", .emptyParentheses, at: 2, 3),
        // The first fault reading from the left: a relation or quotes a key does not take are met before the value.
        Row("actor:>\"a\u{200B}b\"", .operatorNotAllowed(.actor), at: 6, 1),
        Row("actor:>\"abc", .operatorNotAllowed(.actor), at: 6, 1),
        Row("port:\"1\u{200B}\"", .quotesNotAllowed(.port), at: 5, 4),
        Row("pid:\"\\q\"", .quotesNotAllowed(.pid), at: 4, 4),
        Row("port:\"443", .quotesNotAllowed(.port), at: 5, 4),
        Row("a" + String(repeating: "*", count: 17), .wildcardInPlainText, at: 1, 1),
        Row("a*" + String(repeating: "b", count: 5000), .wildcardInPlainText, at: 1, 1),
        Row(String(repeating: "b", count: 4097) + "*", .valueTooLong, at: 0, 4097),
        // Offsets count Unicode scalars: an emoji is one, a decomposed letter two.
        Row("\"🙂🙂\" foo:x", .unknownKey(suggestion: nil), at: 5, 3),
        Row("e\u{301} foo:x", .unknownKey(suggestion: nil), at: 3, 3),
        Row("\"👨‍👩‍👧\" (", .hiddenCharacter("\u{200D}"), at: 2, 1),
        Row("\"👨\\u{200D}👩\" (", .unclosedParenthesis, at: 13, 1),
    ]

    @Test(arguments: rows)
    func `each error says what is wrong and where`(_ row: Row) {
        let error = parseError(row.input, for: row.subject)
        #expect(error?.reason == row.reason)
        #expect(error?.offset == row.offset)
        #expect(error?.length == row.length)
        if let error {
            #expect(isWithin(error, scalarCount: row.input.unicodeScalars.count))
        }
    }
}
