// SPDX-License-Identifier: Apache-2.0

import SightCore

/// How many marks a letter of a name may carry.
///
/// Marks do not make a line higher: a stack of them draws over the lines above and below it, and a program could lay
/// its own name over a host or a reason that way. A letter beyond these limits ends the name, even in Tibetan
/// and Hebrew spellings that use five marks or more.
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
        /// Whether one mark comes twice in a row.
        var repeats = false

        /// Whether the marks exceed a display limit.
        var isStack: Bool {
            count > maximumMarksInARow || over > maximumMarksOver || under > maximumMarksUnder || repeats
        }
    }

    /// Whether the name must end before this character.
    static func isStack(_ character: Character) -> Bool {
        let scalars = character.unicodeScalars
        guard !scalars.contains(where: ObservedString.isMarkAsLetter) else { return true }
        guard scalars.count > 1 else { return false }
        return scalars.count > maximumScalarsPerCharacter || rows(of: character).contains { $0.isStack }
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
