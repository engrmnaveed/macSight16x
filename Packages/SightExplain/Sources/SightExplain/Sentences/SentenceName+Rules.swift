// SPDX-License-Identifier: Apache-2.0

import SightCore

extension SentenceName {
    /// The first-strong isolate: the text after it takes its direction from its own first letter.
    static let firstStrongIsolate: Unicode.Scalar = "\u{2068}"

    /// The pop directional isolate, which ends the isolate.
    static let popDirectionalIsolate: Unicode.Scalar = "\u{2069}"

    /// What a cut name ends with.
    static let ellipsis = "\u{2026}"

    /// The blank Braille pattern: it draws as a space, and is neither white space nor default-ignorable.
    static let blankBraille: UInt32 = 0x2800

    /// The object replacement character: a symbol that stands for an object a text view embeds, and draws nothing
    /// when there is none.
    static let objectReplacement: UInt32 = 0xFFFC

    /// Steps 1 to 3: the text cleaned for display, with single spaces and no combining mark or joiner first or after
    /// white space, or `nil` when nothing readable is left.
    static func readable(_ text: ObservedString) -> String? {
        guard let cleaned = ObservedString(forSentence(text.untrusted)).displayText else { return nil }
        var scalars = String.UnicodeScalarView()
        var spaceWaiting = false
        for scalar in cleaned.unicodeScalars {
            if scalar.properties.isWhitespace {
                spaceWaiting = true
                continue
            }
            if scalars.isEmpty || spaceWaiting, isMark(scalar) || isJoiner(scalar) {
                // A mark or a joiner first would attach to whatever the sentence draws before the name, and one after
                // white space would draw on the space: a comma below (U+0326) as a comma, a double vertical line above
                // (U+030E) as a quotation mark (the lead's ruling G3 on M2-10). A variation selector is a mark too.
                continue
            }
            if spaceWaiting, !scalars.isEmpty {
                scalars.append(" ")
            }
            spaceWaiting = false
            scalars.append(scalar)
        }
        // Display cleaning left no default-ignorable character but joiners and variation selectors, and neither can
        // come first, so whatever comes first is readable.
        return scalars.isEmpty ? nil : String(scalars)
    }

    /// Step 1's additions for a sentence, before display cleaning: private-use characters, which a font may draw as
    /// anything (Apple's fonts draw U+F8FF as the Apple logo), and every format character but the two joiners are
    /// taken out, as the registry's rule for names refuses them (actors-and-agents §3). Display cleaning already takes
    /// out the format characters that are default-ignorable; these are the rest, such as the Arabic number signs
    /// (U+0600 to U+0605, U+06DD), U+070F, U+08E2, U+110BD, the interlinear annotation marks (U+FFF9 to U+FFFB) and
    /// U+13430. The object replacement character, a symbol that draws nothing, is taken out with them. The blank
    /// Braille pattern, which draws as a space, becomes one. `SightCore`'s cleaning, which other views use, is not
    /// changed.
    static func forSentence(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .privateUse:
                continue
            case .format where !isJoiner(scalar):
                continue
            case _ where scalar.value == objectReplacement:
                continue
            default:
                scalars.append(scalar.value == blankBraille ? " " : scalar)
            }
        }
        return String(scalars)
    }

    /// What step 4 keeps of a readable name.
    struct Kept {
        /// The text kept, without its ellipsis, or `nil` when nothing readable is left before the cut.
        let text: String?
        /// Whether the name was cut, for any reason, and so shows the ellipsis.
        let isCut: Bool
        /// Whether the name held a quotation mark, before which it was cut.
        let atQuotationMark: Bool
    }

    /// Step 4: what is kept of a readable name: the text past the quotation marks at its start and before the next one
    /// the exception does not spare (`quotationCut(_:)`), cut to its length.
    static func cut(_ text: String) -> Kept {
        let quotation = quotationCut(text)
        let rest = text[quotation.start ..< (quotation.end ?? text.endIndex)]
        var kept: [Character] = []
        var tooLong = false
        for character in rest {
            if character.unicodeScalars.count > maximumScalarsPerCharacter || kept.count == maximumCharacters {
                tooLong = true
                break
            }
            kept.append(character)
        }
        let atQuotationMark = quotation.passedOver || quotation.end != nil
        guard atQuotationMark || tooLong else { return Kept(text: text, isCut: false, atQuotationMark: false) }
        // Room for the ellipsis, and nothing before it that draws as a gap or joins to it, nor a quotation mark the
        // exception spared for a neighbour the cut took away (ruling G6: the exception is read in what is shown).
        var left = String(kept.prefix(maximumCharacters - 1))
        var droppedMark = false
        while true {
            var scalars = left.unicodeScalars
            while let last = scalars.last, last.properties.isWhitespace || isJoiner(last) {
                scalars.removeLast()
            }
            left = String(scalars)
            guard let last = left.last, holdsQuotationMark(last) else { break }
            left.removeLast()
            droppedMark = true
        }
        // The name's first scalar is readable (`readable(_:)`), so only a name cut before its first character, by a
        // stack of marks, or made of quotation marks alone, is left with nothing.
        return Kept(text: left.isEmpty ? nil : left, isCut: true, atQuotationMark: atQuotationMark || droppedMark)
    }

    /// Step 5: the kept text with its ellipsis if it was cut, wrapped in an isolate pair if it is not all ASCII. The
    /// ellipsis, which is not ASCII, belongs to the name and goes inside the pair, but does not make an ASCII name
    /// need one.
    static func isolated(_ kept: String, isCut: Bool) -> String {
        let shown = isCut ? kept + ellipsis : kept
        guard kept.unicodeScalars.contains(where: { !$0.isASCII }) else { return shown }
        var wrapped = String.UnicodeScalarView()
        wrapped.append(firstStrongIsolate)
        wrapped.append(contentsOf: shown.unicodeScalars)
        wrapped.append(popDirectionalIsolate)
        return String(wrapped)
    }

    /// Whether a scalar is a combining mark: nonspacing, spacing or enclosing.
    static func isMark(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .nonspacingMark, .spacingMark, .enclosingMark: true
        default: false
        }
    }

    /// Whether a scalar is the zero-width joiner or non-joiner.
    static func isJoiner(_ scalar: Unicode.Scalar) -> Bool {
        scalar.value == 0x200C || scalar.value == 0x200D
    }
}
