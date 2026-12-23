// SPDX-License-Identifier: Apache-2.0

/// How many marks a letter of a name may carry.
///
/// Marks do not make a line higher: a stack of them draws over the lines above and below it, and a program could lay
/// its own name over a host or a reason that way. So a letter that carries more marks than one of any script needs ends
/// the name, as a character of more than `maximumScalarsPerCharacter` scalars does.
///
/// The numbers are the least that keep the words of `SentenceNameStackTests` whole. The first two rules are those
/// Unicode's security report gives for unlikely sequences of marks (UTS #39, §5.4). They alone still let four marks
/// stand under each other, one and a half lines deep, so accents are counted by side as well.
extension SentenceName {
    /// The most marks in a row on one letter, spacing marks apart: Burmese needs four.
    static let maximumMarksInARow = 4

    /// The most accents over a letter: Vietnamese, Greek and Livonian need two.
    static let maximumMarksOver = 2

    /// The most accents under a letter.
    static let maximumMarksUnder = 1

    /// The marks of a letter, counted.
    struct MarkRow {
        /// Every nonspacing and enclosing mark.
        var count = 0
        /// Those of a class that stands over a letter, one on the other.
        var over = 0
        /// Those of a class that stands under it.
        var under = 0
        /// Whether one mark comes twice in a row, which no script writes.
        var repeats = false

        /// Whether no letter of any script needs so many.
        var isStack: Bool {
            count > maximumMarksInARow || over > maximumMarksOver || under > maximumMarksUnder || repeats
        }
    }

    /// Whether a character is a stack of marks no script needs.
    static func isStack(_ character: Character) -> Bool {
        let scalars = character.unicodeScalars
        guard !scalars.contains(where: isMarkAsLetter) else { return true }
        guard scalars.count > 1 else { return false }
        return scalars.count > maximumScalarsPerCharacter || rows(of: character).contains { $0.isStack }
    }

    /// Whether a scalar is an Arabic vowel sign that Unicode has as a letter: the forms of U+FC5E to U+FC63 and U+FE70
    /// to U+FE7F, kept only for text of older encodings, and the small waw and yeh of the Quran's spelling. They have
    /// no width, so any number of them stands on one spot, and each is a character of its own, which no count of a
    /// letter's marks reaches. A name is written with the marks themselves (U+064B to U+0652), which are counted.
    static func isMarkAsLetter(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x6E5, 0x6E6, 0xFC5E ... 0xFC63, 0xFE70 ... 0xFE7F: true
        default: false
        }
    }

    /// The marks of each letter of a character, which in some scripts is several letters joined. A joiner and a spacing
    /// mark between two marks part nothing: both marks still draw on the one letter.
    static func rows(of character: Character) -> [MarkRow] {
        var rows: [MarkRow] = []
        var row = MarkRow()
        var last: Unicode.Scalar?
        for scalar in character.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .nonspacingMark, .enclosingMark:
                row.count += 1
                row.repeats = row.repeats || scalar == last
                last = scalar
                switch scalar.properties.canonicalCombiningClass {
                case .attachedAbove, .attachedAboveRight, .aboveLeft, .above, .aboveRight, .doubleAbove:
                    row.over += 1
                case .attachedBelow, .belowLeft, .below, .belowRight, .doubleBelow, .iotaSubscript:
                    row.under += 1
                default:
                    break
                }
            case .spacingMark:
                break
            case _ where isJoiner(scalar):
                break
            default:
                rows.append(row)
                (row, last) = (MarkRow(), nil)
            }
        }
        return rows + [row]
    }
}
