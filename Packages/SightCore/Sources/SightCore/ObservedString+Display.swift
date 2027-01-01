// SPDX-License-Identifier: Apache-2.0

public extension ObservedString {
    /// The text as it may be shown on screen or in a notification, or `nil` when nothing readable is left. For
    /// display only: never build anything else from it. The words for a name with nothing readable are the caller's.
    ///
    /// Exactly, in this order:
    /// 1. Line breaks and tabs become a space: U+0009 to U+000D, U+0085, U+2028 and U+2029. Other control characters
    ///    (general category Cc) are taken out. Default-ignorable code points (the Unicode property
    ///    `Default_Ignorable_Code_Point`) are taken out: zero-width spaces, U+FEFF, fillers such as U+3164, tag
    ///    characters, soft hyphens, and the characters that set or override the direction of text (U+061C, U+200E,
    ///    U+200F, U+202A to U+202E, U+2066 to U+2069). The zero-width joiner and non-joiner and the variation
    ///    selectors, which scripts and emoji need, are judged by their neighbours next.
    /// 2. Keep the first four nonspacing or enclosing marks per letter, counting Arabic signs encoded as letters.
    ///    A spacing mark, U+00A8, a joiner or a variation selector between them starts no new letter. Some Tibetan
    ///    and Hebrew spellings use more than four and lose the extra marks here only.
    /// 3. A variation selector is kept only after a scalar it can vary: one that is not white space, a joiner or
    ///    another selector.
    /// 4. A zero-width joiner or non-joiner (U+200D, U+200C) is kept only between two scalars it can join: each
    ///    non-ASCII, not white space and not a joiner. So "Claude", a joiner, " Code" reads "Claude Code".
    /// 5. Everything else is kept as it is, including letters and emoji.
    /// 6. If no scalar is left other than white space (the Unicode property `White_Space`, no-break spaces included),
    ///    default-ignorable code points and U+2800 (the blank Braille pattern), the result is `nil`, never an empty
    ///    or blank-looking string.
    ///
    /// The cost of taking out tag characters: the three flags built from tag sequences (England, Scotland, Wales)
    /// show as a plain black flag.
    ///
    /// A direction override could make a name read as something it is not ("exe.txt" shown as "txt.exe"), a line
    /// break could push the rest of a row out of view, and invisible characters could make two names look the same or
    /// a name look empty.
    var displayText: String? {
        cleaned(limitingMarks: true)
    }

    /// Still untrusted. `SentenceName` needs to see every mark after control characters are removed so it can
    /// end a name before an overfull letter and show the cut. Use `displayText` for display.
    var untrustedForSentence: String? {
        cleaned(limitingMarks: false)
    }

    /// Arabic vowel signs encoded as letters can draw on one spot. These include the small waw and yeh.
    /// `displayText` counts them with the other marks and `SentenceName` cuts before the first one.
    static func isMarkAsLetter(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x6E5, 0x6E6, 0xFC5E ... 0xFC63, 0xFE70 ... 0xFE7F: true
        default: false
        }
    }
}

extension ObservedString {
    private func cleaned(limitingMarks: Bool) -> String? {
        var marks = 0
        var selected: [Unicode.Scalar] = []
        for input in untrusted.unicodeScalars {
            let scalar: Unicode.Scalar
            if Self.displayBreaks.contains(input.value) {
                scalar = " "
            } else {
                guard Self.passesFirstStep(input) else { continue }
                scalar = input
            }
            if scalar.properties.isVariationSelector {
                guard let base = selected.last, Self.canBeVaried(base) else { continue }
            } else if limitingMarks, !Self.fits(scalar, marks: &marks) {
                continue
            }
            selected.append(scalar)
        }
        var kept = String.UnicodeScalarView()
        for (index, scalar) in selected.enumerated() {
            if Self.joiners.contains(scalar.value) {
                guard index > 0, index + 1 < selected.count,
                      Self.canBeJoined(selected[index - 1]), Self.canBeJoined(selected[index + 1])
                else { continue }
            }
            kept.append(scalar)
        }
        return kept.contains(where: Self.isReadable) ? String(kept) : nil
    }

    /// Count marks on one letter, even across a joiner or a spacing mark. A variation selector was handled above.
    private static func fits(_ scalar: Unicode.Scalar, marks: inout Int) -> Bool {
        let category = scalar.properties.generalCategory
        if category == .nonspacingMark || category == .enclosingMark || isMarkAsLetter(scalar) {
            guard marks < 4 else { return false }
            marks += 1
        } else if category != .spacingMark, category != .format, scalar.value != 0xA8 {
            marks = 0
        }
        return true
    }

    /// Line breaks and tabs, shown as a space.
    static let displayBreaks: Set<UInt32> = [0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x85, 0x2028, 0x2029]

    /// The zero-width non-joiner and joiner: default-ignorable, but scripts and emoji need them.
    static let joiners: Set<UInt32> = [0x200C, 0x200D]

    /// The blank Braille pattern: not white space and not default-ignorable, but it draws nothing.
    static let blankBraille: UInt32 = 0x2800

    /// Whether a character that is not a break survives the first step: not a control character, and not
    /// default-ignorable unless it is a joiner or a variation selector.
    static func passesFirstStep(_ scalar: Unicode.Scalar) -> Bool {
        let properties = scalar.properties
        if properties.generalCategory == .control {
            return false
        }
        if properties.isDefaultIgnorableCodePoint {
            return joiners.contains(scalar.value) || properties.isVariationSelector
        }
        return true
    }

    /// Whether a variation selector after this scalar has something to vary.
    static func canBeVaried(_ scalar: Unicode.Scalar) -> Bool {
        !scalar.properties.isWhitespace && !joiners.contains(scalar.value) && !scalar.properties.isVariationSelector
    }

    /// Whether a joiner beside this scalar has something to join.
    static func canBeJoined(_ scalar: Unicode.Scalar) -> Bool {
        !scalar.isASCII && !scalar.properties.isWhitespace && !joiners.contains(scalar.value)
    }

    /// Whether a scalar shows something to read.
    static func isReadable(_ scalar: Unicode.Scalar) -> Bool {
        !scalar.properties.isWhitespace && !scalar.properties.isDefaultIgnorableCodePoint
            && scalar.value != blankBraille
    }
}
