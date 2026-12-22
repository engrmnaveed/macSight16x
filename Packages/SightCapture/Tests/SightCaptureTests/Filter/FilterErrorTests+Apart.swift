// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import Testing

/// Parts of a term written apart from each other, or put together with the wrong sign: the error is what is wrong with
/// the term once it is written as the hint says, and only when nothing is, how it is written.
extension FilterErrorTests {
    static let apartRows: [Row] = [
        // A key that is not for the subject, whatever is written apart from it.
        Row("sent > 1MB", .keyNotForSubject(.sent), at: 0, 4, for: .packets),
        Row("sent>1MB", .keyNotForSubject(.sent), at: 0, 4, for: .packets),
        Row("tls <= 1.2", .keyNotForSubject(.tls), at: 0, 3, for: .packets),
        Row("verdict > held", .keyNotForSubject(.verdict), at: 0, 7, for: .packets),
        Row("verdict=held", .keyNotForSubject(.verdict), at: 0, 7, for: .packets),
        Row("VERDICT = held", .keyNotForSubject(.verdict), at: 0, 7, for: .packets),
        Row("sent :>1MB", .keyNotForSubject(.sent), at: 0, 4, for: .packets),
        Row("rule : x", .keyNotForSubject(.rule), at: 0, 4, for: .packets),
        Row("actor:x (sent > 1MB)", .keyNotForSubject(.sent), at: 9, 4, for: .packets),
        Row("verdict: >held", .keyNotForSubject(.verdict), at: 0, 7, for: .packets),
        Row("length > 5", .keyNotForSubject(.length), at: 0, 6),
        Row("length=5", .keyNotForSubject(.length), at: 0, 6),
        Row("length > 5", .looseComparison(.length), at: 0, 8, for: .packets),
        Row("length=5", .equalsForColon(.length), at: 0, 7, for: .packets),
        // A relation apart from a key that is not compared, or from none.
        Row("host: >a", .operatorNotAllowed(.host), at: 0, 7),
        Row("host: >=a", .operatorNotAllowed(.host), at: 0, 8),
        Row("host: > a", .operatorNotAllowed(.host), at: 0, 7),
        Row("host :>a", .operatorNotAllowed(.host), at: 0, 7),
        Row("host : >=a", .operatorNotAllowed(.host), at: 0, 9),
        Row("host=>a", .operatorNotAllowed(.host), at: 0, 6),
        Row("pid:\t \n<5", .operatorNotAllowed(.pid), at: 0, 8),
        Row("has: >host", .operatorNotAllowed(.has), at: 0, 6, for: .packets),
        Row("x (actor: <y)", .operatorNotAllowed(.actor), at: 3, 8),
        Row("host: >", .operatorNotAllowed(.host), at: 0, 7),
        Row("tls: >none", .operatorNotAllowed(.tls), at: 0, 6),
        Row("tls > none", .operatorNotAllowed(.tls), at: 0, 5),
        Row("tls :>none", .operatorNotAllowed(.tls), at: 0, 6),
        Row("tls:> none", .operatorNotAllowed(.tls), at: 4, 1),
        Row("tls:> = none", .operatorNotAllowed(.tls), at: 0, 7),
        Row("port: >443", .looseComparison(.port), at: 0, 7),
        // A value that is missing: the end, a parenthesis, a keyword or another term comes where it goes.
        Row("sent:> ", .missingValue(.sent), at: 0, 6),
        Row("sent:>= \t\n", .missingValue(.sent), at: 0, 7),
        Row("(sent:> )", .missingValue(.sent), at: 1, 6),
        Row("sent:> (a)", .missingValue(.sent), at: 0, 6),
        Row("length:< ", .missingValue(.length), at: 0, 8, for: .packets),
        Row("sent:> or x", .missingValue(.sent), at: 0, 6),
        Row("sent:> AND x", .missingValue(.sent), at: 0, 6),
        Row("sent > not x", .missingValue(.sent), at: 0, 6),
        Row("sent:> port:5", .missingValue(.sent), at: 0, 6),
        Row("sent: >", .missingValue(.sent), at: 0, 7),
        Row("sent >", .missingValue(.sent), at: 0, 6),
        Row("actor =", .missingValue(.actor), at: 0, 7),
        Row("actor : or x", .missingValue(.actor), at: 0, 7),
        Row("sent\n\t :", .missingValue(.sent), at: 0, 8),
        Row("sent:>= 1MB", .looseComparison(.sent), at: 0, 7),
        Row("sent:> 1MB or x", .looseComparison(.sent), at: 0, 6),
        Row("actor :or", .looseComparison(.actor), at: 6, 1),
        Row("actor=or", .equalsForColon(.actor), at: 0, 6),
        // Dots and digits that are no number, before a word that is a unit.
        Row("sent:... MB", .badValue(.sent), at: 5, 3),
        Row("sent:>... MB", .badValue(.sent), at: 6, 3),
        Row("sent:. KB", .badValue(.sent), at: 5, 1),
        Row("sent:1. KB", .badValue(.sent), at: 5, 2),
        Row("sent:.5 KB", .badValue(.sent), at: 5, 2),
        Row("sent:1.2.3 KB", .badValue(.sent), at: 5, 5),
        Row("sent:1.2345 KB", .badValue(.sent), at: 5, 6),
        Row("length:1..5 b", .badValue(.length), at: 7, 4, for: .packets),
        Row("duration:... s", .badValue(.duration), at: 9, 3),
        // A number and a unit apart from it that do not read together: both are marked.
        Row("sent:1.5 B", .badValue(.sent), at: 5, 5),
        Row("sent:18446745 TB", .outOfRange(.sent), at: 5, 11),
        Row("sent:>=1.0005  KB x", .badValue(.sent), at: 7, 6),
        Row("duration:1.5\tms", .badValue(.duration), at: 9, 6),
        Row("sent > 1.5 B", .badValue(.sent), at: 7, 5),
        Row("sent:18446744 TB", .unitApart(.sent), at: 5, 11),
        Row("sent:1.234 KB", .unitApart(.sent), at: 5, 8),
        Row("duration:0.5 h", .unitApart(.duration), at: 9, 5),
        Row("sent > 5 KB", .looseComparison(.sent), at: 0, 6),
        Row("sent:> =5 KB", .looseComparison(.sent), at: 0, 8),
        // A colon standing apart from its key is marked alone, when joining it is all the term needs to be a filter.
        Row("sent :>1MB", .looseComparison(.sent), at: 5, 1),
        Row("sent :>=1MB", .looseComparison(.sent), at: 5, 1),
        Row("sent :1MB", .looseComparison(.sent), at: 5, 1),
        Row("sent :>1MB or x", .looseComparison(.sent), at: 5, 1),
        Row("actor ::", .looseComparison(.actor), at: 6, 1),
        Row("(actor :\"x\")", .looseComparison(.actor), at: 7, 1),
        Row("length :5", .looseComparison(.length), at: 7, 1, for: .packets),
        Row("foo : x", .notAKeyName, at: 4, 1),
        // The whole term is marked when more of it is written apart: the colon joined, it would be refused again.
        Row("sent : 1MB", .looseComparison(.sent), at: 0, 10),
        Row("sent : > 1MB", .looseComparison(.sent), at: 0, 12),
        Row("sent :> 1MB", .looseComparison(.sent), at: 0, 11),
        Row("sent :> =1MB", .looseComparison(.sent), at: 0, 12),
        Row("sent : >1MB", .looseComparison(.sent), at: 0, 11),
        Row("sent :1 MB", .looseComparison(.sent), at: 0, 10),
        Row("sent :>1 MB x", .looseComparison(.sent), at: 0, 11),
        Row("actor : x y", .looseComparison(.actor), at: 0, 9),
        Row("x (actor\t: \"a b\") y", .looseComparison(.actor), at: 3, 13),
        Row("length : 5", .looseComparison(.length), at: 0, 10, for: .packets),
        // One `=` or several stand for the colon.
        Row("port==443", .equalsForColon(.port), at: 0, 6),
        Row("port = = 443", .equalsForColon(.port), at: 0, 8),
        Row("sent=>5", .equalsForColon(.sent), at: 0, 5),
        Row("sent = > 5 KB", .equalsForColon(.sent), at: 0, 6),
        // A value the key refuses, or a character no value holds, written apart from its key.
        Row("port :99999", .outOfRange(.port), at: 6, 5),
        Row("port = 99999", .outOfRange(.port), at: 7, 5),
        Row("sent ::", .badValue(.sent), at: 6, 1),
        Row("sent > foo", .badValue(.sent), at: 7, 3),
        Row("sent:> \"1MB\"", .quotesNotAllowed(.sent), at: 7, 5),
        Row("host = 203.0.113.7", .looksLikeAddress, at: 7, 11),
        Row("host : *", .wildcardAlone(.host), at: 7, 1),
        Row("actor :\"a", .unclosedQuote, at: 7, 1),
        Row("actor : \u{200B}", .hiddenCharacter("\u{200B}"), at: 8, 1),
        Row("actor : \u{301}a", .markWithoutBase("\u{301}"), at: 8, 1),
        Row("actor = \"a\"b", .textAfterQuote, at: 11, 1),
        Row("actor = a\"b\"", .quoteInsideWord, at: 9, 1),
        Row("port = 80,443", .reserved(","), at: 9, 1),
        Row("sent:> >1", .reserved(">"), at: 7, 1),
        // A dash before a term "not" would not mend.
        Row("-verdict:new", .keyNotForSubject(.verdict), at: 1, 7, for: .packets),
        Row("-verdict:new", .dashForNot, at: 0, 1),
        Row("x -port:99999", .outOfRange(.port), at: 8, 5),
        Row("-host:>a", .operatorNotAllowed(.host), at: 6, 1),
        Row("-host:", .missingValue(.host), at: 1, 5),
        // A dash and parts written apart: first the parts, then the dash.
        Row("-sent:> 1MB", .looseComparison(.sent), at: 1, 6),
        Row("-sent:5 KB", .unitApart(.sent), at: 6, 4),
        Row("-sent > 1MB", .looseComparison(.sent), at: 1, 6),
        Row("-sent>1MB", .looseComparison(.sent), at: 1, 5),
        Row("-actor :x", .looseComparison(.actor), at: 7, 1),
        Row("-actor : x", .looseComparison(.actor), at: 1, 9),
        Row("-port=443", .equalsForColon(.port), at: 1, 5),
        // A key that is not for the subject, or another fault of the term, after a dash and written apart.
        Row("-sent > 1MB", .keyNotForSubject(.sent), at: 1, 4, for: .packets),
        Row("-verdict=new", .keyNotForSubject(.verdict), at: 1, 7, for: .packets),
        Row("x -VERDICT :new", .keyNotForSubject(.verdict), at: 3, 7, for: .packets),
        Row("-length > 5", .keyNotForSubject(.length), at: 1, 6),
        Row("-host > a", .operatorNotAllowed(.host), at: 1, 6),
        Row("-sent > foo", .badValue(.sent), at: 8, 3),
        Row("-sent >", .missingValue(.sent), at: 1, 6),
        // No key after the dash, or no word before it that is one.
        Row("-foo > x", .reserved(">"), at: 5, 1),
        Row("--sent > 1MB", .reserved(">"), at: 7, 1),
        Row("- > 1MB", .reserved(">"), at: 2, 1),
        Row("xsent > 1MB", .reserved(">"), at: 6, 1),
        Row("+port = 443", .reserved("="), at: 6, 1),
        Row("+port : 443", .notAKeyName, at: 6, 1),
        Row("-foo : x", .notAKeyName, at: 5, 1),
        // The key after `has:`, once the term is written together; `has:` takes no comparison.
        Row("has = verdict", .keyNotForSubject(.verdict), at: 6, 7, for: .packets),
        Row("-has :verdict", .keyNotForSubject(.verdict), at: 6, 7, for: .packets),
        Row("has > verdict", .operatorNotAllowed(.has), at: 0, 5, for: .packets),
        Row("-port:80,443", .reserved(","), at: 8, 1),
        Row("-\"a", .unclosedQuote, at: 1, 1),
        Row("-\"\"", .emptyValue, at: 1, 2),
        Row("-actor:\"a\"", .dashForNot, at: 0, 1),
        Row("(-host:x)", .dashForNot, at: 1, 1),
        Row("-(foo:x)", .dashForNot, at: 0, 1),
    ]

    @Test(arguments: apartRows)
    func `a term whose parts are written apart says what is wrong with it, and where`(_ row: Row) {
        let error = parseError(row.input, for: row.subject)
        #expect(error?.reason == row.reason)
        #expect(error?.offset == row.offset)
        #expect(error?.length == row.length)
    }

    static let suggestionRows: [Row] = [
        Row("verison:1.3", .unknownKey(suggestion: nil), at: 0, 7, for: .packets),
        Row("verdit:new", .unknownKey(suggestion: .verdict), at: 0, 6),
        Row("verdit:new", .unknownKey(suggestion: nil), at: 0, 6, for: .packets),
        Row("lenght:5", .unknownKey(suggestion: nil), at: 0, 6),
        Row("lenght:5", .unknownKey(suggestion: .length), at: 0, 6, for: .packets),
        // An equally close key of the other subject does not hide one of this subject.
        Row("hls:x", .unknownKey(suggestion: .tls), at: 0, 3),
        Row("hls:x", .unknownKey(suggestion: .has), at: 0, 3, for: .packets),
        // A closer name of the other subject is what the word means, so nothing is suggested in its place: `sent:5`
        // would be accepted, and mean something else.
        Row("lenth:5", .unknownKey(suggestion: nil), at: 0, 5),
        Row("lenth:5", .unknownKey(suggestion: .length), at: 0, 5, for: .packets),
        Row("lengt:5", .unknownKey(suggestion: nil), at: 0, 5),
        Row("vesion:1.3", .unknownKey(suggestion: nil), at: 0, 6, for: .packets),
        Row("vesion:1.3", .unknownKey(suggestion: .tls), at: 0, 6),
        Row("version:1.3", .unknownKey(suggestion: nil), at: 0, 7, for: .packets),
        Row("VERSION:1.3", .unknownKey(suggestion: nil), at: 0, 7, for: .packets),
        Row("versio:1.3", .unknownKey(suggestion: nil), at: 0, 6, for: .packets),
        Row("vession:x", .unknownKey(suggestion: .session), at: 0, 7, for: .packets),
    ]

    @Test(arguments: suggestionRows)
    func `the key suggested belongs to the subject, or there is none`(_ row: Row) {
        let error = parseError(row.input, for: row.subject)
        #expect(error?.reason == row.reason)
        #expect(error?.offset == row.offset)
        #expect(error?.length == row.length)
    }

    /// The word itself, and every word one edit from it: a letter taken out, changed or added, or two neighbours
    /// swapped.
    static func near(_ word: String) -> Set<String> {
        let letters = scalars("abcdefghijklmnopqrstuvwxyz")
        let word = scalars(word)
        var near = [word]
        for place in 0 ... word.count {
            for letter in letters {
                near.append(word[..<place] + [letter] + word[place...])
            }
            guard place < word.count else { break }
            near.append(Array(word[..<place]) + word[(place + 1)...])
            for letter in letters {
                near.append(word[..<place] + [letter] + word[(place + 1)...])
            }
            if place > 0 {
                near.append(word[..<(place - 1)] + [word[place], word[place - 1]] + word[(place + 1)...])
            }
        }
        return Set(near.map(text))
    }

    /// Every word at most one edit from a key, or from `version`.
    @Test func `a suggested key belongs to the subject, and nothing of the other subject is closer`() {
        let names = FilterKey.allCases.map { ($0.rawValue, $0) } + FilterKey.otherNames
        for subject in FilterSubject.allCases {
            let own = names.filter { $0.1.subjects.contains(subject) }
            let others = names.filter { !$0.1.subjects.contains(subject) }
            let nearOwn = own.reduce(into: Set()) { $0.formUnion(Self.near($1.0)) }
            for word in nearOwn {
                let suggested = FilterKey.suggestion(for: scalars(word), subject: subject)
                #expect(suggested?.subjects.contains(subject) == true, "\(word), \(subject)")
            }
            for word in others.reduce(into: Set(), { $0.formUnion(Self.near($1.0)) }).subtracting(nearOwn) {
                let suggested = FilterKey.suggestion(for: scalars(word), subject: subject)
                #expect(suggested == nil, "\(word), \(subject): \(String(describing: suggested))")
            }
        }
    }
}
