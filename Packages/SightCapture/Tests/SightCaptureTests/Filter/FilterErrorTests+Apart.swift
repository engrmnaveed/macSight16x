// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import Testing

/// Parts of a term written apart from each other, and keys that are close to one: the error is the one whose hint does
/// not lead to a second refusal.
extension FilterErrorTests {
    static let apartRows: [Row] = [
        // A key that is not for the subject is met before whatever is written apart from it.
        Row("sent > 1MB", .keyNotForSubject(.sent), at: 0, 4, for: .packets),
        Row("sent>1MB", .keyNotForSubject(.sent), at: 0, 4, for: .packets),
        Row("tls <= 1.2", .keyNotForSubject(.tls), at: 0, 3, for: .packets),
        Row("verdict > held", .keyNotForSubject(.verdict), at: 0, 7, for: .packets),
        Row("verdict=held", .keyNotForSubject(.verdict), at: 0, 7, for: .packets),
        Row("VERDICT = held", .keyNotForSubject(.verdict), at: 0, 7, for: .packets),
        Row("sent :>1MB", .keyNotForSubject(.sent), at: 0, 4, for: .packets),
        Row("rule : x", .keyNotForSubject(.rule), at: 0, 4, for: .packets),
        Row("actor:x (sent > 1MB)", .keyNotForSubject(.sent), at: 9, 4, for: .packets),
        Row("length > 5", .keyNotForSubject(.length), at: 0, 6),
        Row("length=5", .keyNotForSubject(.length), at: 0, 6),
        Row("length > 5", .looseComparison(.length), at: 0, 8, for: .packets),
        Row("length=5", .equalsForColon(.length), at: 0, 7, for: .packets),
        // A relation after the colon and a space, for a key that is not compared.
        Row("host: >a", .operatorNotAllowed(.host), at: 0, 7),
        Row("host: >=a", .operatorNotAllowed(.host), at: 0, 8),
        Row("host: > a", .operatorNotAllowed(.host), at: 0, 7),
        Row("pid:\t \n<5", .operatorNotAllowed(.pid), at: 0, 8),
        Row("has: >host", .operatorNotAllowed(.has), at: 0, 6, for: .packets),
        Row("x (actor: <y)", .operatorNotAllowed(.actor), at: 3, 8),
        Row("host: >", .operatorNotAllowed(.host), at: 0, 7),
        Row("verdict: >held", .keyNotForSubject(.verdict), at: 0, 7, for: .packets),
        Row("port: >443", .looseComparison(.port), at: 0, 7),
        // A relation with nothing after it but spaces, then the end or a parenthesis.
        Row("sent:> ", .missingValue(.sent), at: 0, 6),
        Row("sent:>= \t\n", .missingValue(.sent), at: 0, 7),
        Row("(sent:> )", .missingValue(.sent), at: 1, 6),
        Row("sent:> (a)", .missingValue(.sent), at: 0, 6),
        Row("length:< ", .missingValue(.length), at: 0, 8, for: .packets),
        Row("sent:>= 1MB", .looseComparison(.sent), at: 0, 7),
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
        Row("sent:1.234 KB", .unitApart(.sent), at: 5, 8),
        Row("duration:0.5 h", .unitApart(.duration), at: 9, 5),
        // A colon standing apart from its key is marked alone, whatever comes after it.
        Row("sent :>1MB", .looseComparison(.sent), at: 5, 1),
        Row("sent :>=1MB", .looseComparison(.sent), at: 5, 1),
        Row("sent :1MB", .looseComparison(.sent), at: 5, 1),
        Row("sent : > 1MB", .looseComparison(.sent), at: 5, 1),
        Row("sent\n\t :", .looseComparison(.sent), at: 7, 1),
        Row("sent ::", .looseComparison(.sent), at: 5, 1),
        Row("(actor :\"x\")", .looseComparison(.actor), at: 7, 1),
        Row("host :>a", .looseComparison(.host), at: 5, 1),
        Row("length :5", .looseComparison(.length), at: 7, 1, for: .packets),
        Row("foo : x", .notAKeyName, at: 4, 1),
        // The key suggested belongs to the subject, or there is none.
        Row("verison:1.3", .unknownKey(suggestion: nil), at: 0, 7, for: .packets),
        Row("verdit:new", .unknownKey(suggestion: .verdict), at: 0, 6),
        Row("verdit:new", .unknownKey(suggestion: nil), at: 0, 6, for: .packets),
        Row("lenght:5", .unknownKey(suggestion: nil), at: 0, 6),
        Row("lenght:5", .unknownKey(suggestion: .length), at: 0, 6, for: .packets),
        // A closer or equally close key of the other subject does not hide one of this subject.
        Row("hls:x", .unknownKey(suggestion: .tls), at: 0, 3),
        Row("hls:x", .unknownKey(suggestion: .has), at: 0, 3, for: .packets),
        Row("version:1.3", .unknownKey(suggestion: .session), at: 0, 7, for: .packets),
    ]

    @Test(arguments: apartRows)
    func `parts written apart, and keys nearly right, say what is wrong and where`(_ row: Row) {
        let error = parseError(row.input, for: row.subject)
        #expect(error?.reason == row.reason)
        #expect(error?.offset == row.offset)
        #expect(error?.length == row.length)
    }

    /// Every name with one letter taken out, changed or added, or two neighbours swapped.
    @Test func `a suggested key always belongs to the subject`() {
        let letters = scalars("abcdefghijklmnopqrstuvwxyz")
        let names = FilterKey.allCases.map(\.rawValue) + FilterKey.otherNames.map(\.0)
        for name in names.map(scalars) {
            var typed: [[Unicode.Scalar]] = [name]
            for place in name.indices {
                var changed = name
                changed.remove(at: place)
                typed.append(changed)
                for letter in letters {
                    changed = name
                    changed[place] = letter
                    typed.append(changed)
                    changed = name
                    changed.insert(letter, at: place)
                    typed.append(changed)
                }
                if place > 0 {
                    changed = name
                    changed.swapAt(place - 1, place)
                    typed.append(changed)
                }
            }
            for subject in FilterSubject.allCases {
                let suggested = typed.compactMap { FilterKey.suggestion(for: $0, subject: subject) }
                #expect(suggested.allSatisfy { $0.subjects.contains(subject) }, "\(text(name)), \(subject)")
                // One edit away from a key of the subject, some key is always suggested.
                if FilterKey(named: name)?.subjects.contains(subject) == true {
                    #expect(suggested.count == typed.count, "\(text(name)), \(subject)")
                }
            }
        }
    }
}
