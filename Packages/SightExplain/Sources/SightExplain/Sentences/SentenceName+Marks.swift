// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The three kinds of punctuation by which a name could pass its own words off as a sentence's (the lead's rulings N2
/// to N5 and G4 to G6 on M2-10), each read in a character's scalars and in what compatibility folding (NFKC) makes of
/// them, so that a full-width, small or vertical form counts as the mark it stands for, and a character that folds to a
/// space and a mark (the cedilla U+00B8) counts as itself.
///
/// - **Punctuation** (N2, by category since G4): a character is punctuation when one of its scalars, or a scalar of
/// what
///   compatibility folding makes of it, has general category Po, Pi, Pf, Sm, Sk or Lm (other, initial and final
///   punctuation, mathematical and modifier symbols, modifier letters), unless that scalar is, or folds to, one of the
///   four that join words: "&", "+", "/" and "#". So the comma, full stop, colon, semicolon, exclamation and question
///   marks and their full-width, small and vertical forms count; so do the punctuation of other scripts (the
///   ideographic full stop and comma, the Arabic comma, the Armenian full stop), the look-alikes the independent review
///   drew (the cedilla, the ratio sign U+2236, the modifier letter triangular colon U+02D0, two dot punctuation U+205A,
///   the Lisu tone letter U+A4FD), and symbols such as "%", "=", "|", "~", "^", "*", "<" and "×". Dashes (Pd), the low
///   line (Pc), currency signs (Sc) and brackets (Ps, Pe) do not. It counts when the next character starts with white
///   space (cleaning made every run of it one space) or when it is the last character the name shows, before any
///   ellipsis a cut added. So "Dr. Cleaner", "Acme, Inc.", "Yahoo!", "100% Pure" and a name cut just after a comma
///   count, and `python3.12`, `node.js`, `Mail.app`, "Me & You" and "C++ Builder" do not. A modifier letter that ends
///   a word in a real name counts too (the Japanese prolonged sound mark U+30FC, the Thai repetition mark U+0E46): such
///   a name is quoted.
/// - **Quotation marks** (N3): a character holds a quotation mark when one of its scalars, or what compatibility
///   folding makes of one, has Unicode's Quotation_Mark property (U+0022, U+0027, U+00AB, U+00BB, U+2018 to U+201F,
///   U+2039, U+203A, U+2E42, U+300C to U+300F, U+301D to U+301F, U+FE41 to U+FE44, U+FF02, U+FF07, U+FF62, U+FF63:
///   double and single, typographic, angle, corner and full-width), is a quotation mark ornament (U+275B to U+2760,
///   U+1F676 to U+1F678), or is a mark drawn as a double quotation mark (U+02BA, U+02DD, U+02EE, U+05F4, U+2033,
///   U+2036, U+3003), the shape of this package's own marks. Only an apostrophe is spared (the lead's rulings G6 and
///   G10 on M2-10): one of U+0027, U+2018, U+2019 and U+FF07, alone as a character, with a letter or a digit directly
///   on each side, is not a quotation mark ("Bob's App", "Hits of the 90's"). It is an allow-list, so a mark a later
///   Unicode adds to the class is cut. No double mark is ever spared; a real name with one inside a word is cut there
///   and shows the ellipsis (a Hebrew acronym written with the gershayim or with U+0022, "Obʺyedineniye"), a stated
///   limit. Two single marks side by side still draw as a double mark and are not cut, a stated limit too (U+2019
///   before U+02BC, or two primes; `docs/engineering/views.md` §12.2). The neighbours are read in
///   what the name shows, after every cut, so an apostrophe the length cut leaves last is dropped. Quotation marks at
///   a name's start, and the white space between them, are passed over, and the name is cut at the next one:
///   "«Госуслуги»" shows "Госуслуги…". Marks drawn as a quotation mark that are not on the list (U+2034, U+02F6, and
///   single ones such as U+02B9, U+02BB, U+02BC, U+2032, U+0060, U+00B4) are a stated limit: this package's marks are
///   double, and single look-alikes are letters in real names.
/// - **Brackets** (N4, and R4 before it): a scalar of general category Ps or Pe (opening or closing punctuation) once
///   the text is folded: "(" and ")", "[" and "]", "{" and "}", the full-width, small, ornamental and corner forms
///   among them.
extension SentenceName {
    /// What a name holds of the three kinds, as the slots of a sentence read it.
    struct Marks: Sendable {
        /// The name holds a bracket, in its whole cleaned text.
        var bracket = false
        /// The name held a quotation mark, before which it was cut.
        var quotationMark = false
        /// What the name shows holds punctuation followed by a space or ending it.
        var sentencePunctuation = false

        /// A name that holds none of them.
        static let none = Marks()
    }

    /// The four characters of the categories below that join words rather than end them: the ampersand, the plus sign,
    /// the solidus and the number sign ("Me & You", "C++", "AC/DC", "#1"), and what folds to one of them.
    static let wordJoiningPunctuation: Set<Unicode.Scalar> = ["&", "+", "/", "#"]

    /// Whether a scalar is of a general category that can end or join a sentence's words (ruling G4): other, initial
    /// or final punctuation (Po, Pi, Pf), a mathematical or modifier symbol (Sm, Sk), or a modifier letter (Lm).
    static func isPunctuationCategory(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .otherPunctuation, .initialPunctuation, .finalPunctuation, .mathSymbol, .modifierSymbol, .modifierLetter:
            true
        default:
            false
        }
    }

    /// The quotation mark ornaments, which Unicode does not give the Quotation_Mark property.
    static let quotationOrnaments: Set<UInt32> = [
        0x275B,
        0x275C,
        0x275D,
        0x275E,
        0x275F,
        0x2760,
        0x1F676,
        0x1F677,
        0x1F678,
    ]

    /// Marks drawn as a double quotation mark: the modifier letters double prime and double apostrophe, the double
    /// acute accent, the Hebrew gershayim, the double primes and the ditto mark.
    static let doubleQuotationLookAlikes: Set<UInt32> = [0x02BA, 0x02DD, 0x02EE, 0x05F4, 0x2033, 0x2036, 0x3003]

    /// The scalars of a character that is not all ASCII, and what compatibility folding makes of them. An ASCII
    /// character folds to itself, so the checks below read it directly.
    static func foldedScalars(_ character: Character) -> [Unicode.Scalar] {
        Array(character.unicodeScalars) +
            Array(String(character).precomposedStringWithCompatibilityMapping.unicodeScalars)
    }

    /// Whether a character is punctuation that can end a sentence's words (rulings N2 and G4): one of its scalars, or a
    /// scalar of what compatibility folding makes of it, is of a category `isPunctuationCategory(_:)` names, and is not
    /// one of the four that join words, before or after folding.
    static func isSentencePunctuation(_ character: Character) -> Bool {
        if character.isASCII {
            return character.unicodeScalars.contains { scalar in
                isPunctuationCategory(scalar) && !wordJoiningPunctuation.contains(scalar)
            }
        }
        for scalar in character.unicodeScalars where isPunctuationCategory(scalar) {
            let folded = String(scalar).precomposedStringWithCompatibilityMapping.unicodeScalars
            guard folded.count == 1, let only = folded.first, wordJoiningPunctuation.contains(only) else { return true }
        }
        let folded = String(character).precomposedStringWithCompatibilityMapping.unicodeScalars
        return folded.contains { scalar in
            isPunctuationCategory(scalar) && !wordJoiningPunctuation.contains(scalar)
        }
    }

    /// Whether a character holds a quotation mark of the class (N3), before the exception is read. In ASCII only U+0022
    /// and U+0027 are quotation marks.
    static func holdsQuotationMark(_ character: Character) -> Bool {
        guard !character.isASCII else { return character == "\"" || character == "'" }
        return foldedScalars(character).contains { scalar in
            scalar.properties.isQuotationMark || quotationOrnaments.contains(scalar.value)
                || doubleQuotationLookAlikes.contains(scalar.value)
        }
    }

    /// The apostrophe in the four forms a name may hold it inside a word: U+0027, the single quotation marks U+2018 and
    /// U+2019, and the full-width U+FF07. An allow-list, so that a mark a later Unicode adds to the class is cut.
    static let apostrophes: Set<Unicode.Scalar> = ["\u{27}", "\u{2018}", "\u{2019}", "\u{FF07}"]

    /// Whether a quotation mark is spared by the exception (the lead's rulings G6 and G10): an apostrophe, alone as a
    /// character (one scalar, so no mark rides on it), with a letter or a digit directly on each side, as in "Bob's"
    /// and "90's". No double mark is ever spared. A modifier letter counts as a letter here, so an apostrophe beside a
    /// single look-alike (U+2019 before U+02BC) is spared, and the two draw as a double mark: a stated limit.
    /// The neighbours are read in the text as it is shown, so a cut that takes one away takes the exception away.
    static func isSpared(_ character: Character, after previous: Character?, before next: Character?) -> Bool {
        let scalars = character.unicodeScalars
        guard scalars.count == 1, let only = scalars.first, apostrophes.contains(only) else { return false }
        return isLetterOrDigit(previous) && isLetterOrDigit(next)
    }

    /// Whether a character starts with a letter or a digit.
    static func isLetterOrDigit(_ character: Character?) -> Bool {
        guard let first = character?.unicodeScalars.first else { return false }
        return ReservedNames.isLetterOrDigit(first)
    }

    /// Where a readable name's text starts once the quotation marks at its start are passed over, and where it ends:
    /// at its first quotation mark after that which the exception does not spare.
    struct QuotationCut {
        /// Where the name starts: past the quotation marks at its start, and the white space between them.
        let start: String.Index
        /// The first quotation mark after `start` that is not spared, or `nil` when there is none.
        let end: String.Index?
        /// Whether quotation marks at the start were passed over.
        let passedOver: Bool
    }

    /// Step 4's reading of quotation marks (N3, and ruling G6): the marks at the start, and the white space between
    /// them, are passed over, and the name is cut at the next mark the exception does not spare.
    static func quotationCut(_ text: String) -> QuotationCut {
        var index = text.startIndex
        var passedOver = false
        while index < text.endIndex {
            let character = text[index]
            if holdsQuotationMark(character) {
                passedOver = true
            } else if character.unicodeScalars.first?.properties.isWhitespace != true {
                break
            }
            index = text.index(after: index)
        }
        let start = index
        var previous: Character?
        while index < text.endIndex {
            let character = text[index]
            let after = text.index(after: index)
            let next = after < text.endIndex ? text[after] : nil
            if holdsQuotationMark(character), !isSpared(character, after: previous, before: next) {
                return QuotationCut(start: start, end: index, passedOver: passedOver)
            }
            previous = character
            index = after
        }
        return QuotationCut(start: start, end: nil, passedOver: passedOver)
    }

    /// Whether what a name shows holds punctuation followed by a space or ending it (N2 and G4). `kept` is the text the
    /// cut left, without the ellipsis.
    static func holdsSentencePunctuation(_ kept: String) -> Bool {
        var waiting = false
        for character in kept {
            if waiting, character.unicodeScalars.first?.properties.isWhitespace == true {
                return true
            }
            waiting = isSentencePunctuation(character)
        }
        return waiting
    }

    /// Whether a name holds a bracket as its sentence name reads it (`Marks.bracket`, in its readable text), without
    /// the rest of the work of making one. An ASCII name is read as it was given: cleaning takes out no bracket and
    /// adds none, and no ASCII character has a stack of marks. Any other name is read in its readable text, which ends
    /// where a stack of marks ends it, so the fold is linear (ruling G7).
    static func holdsBracket(name text: ObservedString) -> Bool {
        let given = text.untrusted
        if given.utf8.allSatisfy({ $0 < 0x80 }) {
            return holdsBracket(given)
        }
        return readable(text).map { holdsBracket($0.text) } ?? false
    }

    /// Whether text holds a bracket of any kind once compatibility forms are folded (N4).
    static func holdsBracket(_ text: String) -> Bool {
        if text.utf8.allSatisfy({ $0 < 0x80 }) {
            // ASCII folds to itself, and its brackets are these six.
            return text.utf8.contains { "()[]{}".utf8.contains($0) }
        }
        return text.precomposedStringWithCompatibilityMapping.unicodeScalars.contains { scalar in
            switch scalar.properties.generalCategory {
            case .openPunctuation, .closePunctuation: true
            default: false
            }
        }
    }
}
