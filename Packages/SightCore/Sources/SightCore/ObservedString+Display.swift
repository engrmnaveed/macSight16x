// SPDX-License-Identifier: Apache-2.0

public extension ObservedString {
    /// The text as it may be shown on screen or in a notification, or `nil` when nothing readable is left. For
    /// display only: never build anything else from it. The words for a name with nothing readable are the caller's.
    ///
    /// Exactly:
    /// - Line breaks and tabs become a space: U+0009 to U+000D, U+0085, U+2028 and U+2029.
    /// - Other control characters (general category Cc) are taken out.
    /// - Default-ignorable code points (the Unicode property `Default_Ignorable_Code_Point`) are taken out: zero-width
    ///   spaces, U+FEFF, fillers such as U+3164, tag characters, soft hyphens, and the characters that set or
    ///   override the direction of text (U+061C, U+200E, U+200F, U+202A to U+202E, U+2066 to U+2069). Kept: the
    ///   zero-width joiner and non-joiner and the variation selectors, which scripts and emoji need.
    /// - Everything else is kept as it is, including letters, marks and emoji.
    /// - If nothing but white space is left (the Unicode property `White_Space`, no-break spaces included), the result
    ///   is `nil`, never an empty or blank string.
    ///
    /// A direction override could make a name read as something it is not ("exe.txt" shown as "txt.exe"), a line
    /// break could push the rest of a row out of view, and invisible characters could make two names look the same or
    /// a name look empty.
    var displayText: String? {
        var kept = String.UnicodeScalarView()
        for scalar in untrusted.unicodeScalars {
            if Self.displayBreaks.contains(scalar.value) {
                kept.append(" ")
            } else if Self.isShown(scalar) {
                kept.append(scalar)
            }
        }
        let text = String(kept)
        return text.allSatisfy(\.isWhitespace) ? nil : text
    }
}

extension ObservedString {
    /// Line breaks and tabs, shown as a space.
    static let displayBreaks: Set<UInt32> = [0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x85, 0x2028, 0x2029]

    /// The zero-width non-joiner and joiner: default-ignorable, but scripts and emoji need them.
    static let joiners: Set<UInt32> = [0x200C, 0x200D]

    /// Whether a character that is not a break is kept.
    static func isShown(_ scalar: Unicode.Scalar) -> Bool {
        let properties = scalar.properties
        if properties.generalCategory == .control {
            return false
        }
        if properties.isDefaultIgnorableCodePoint {
            return joiners.contains(scalar.value) || properties.isVariationSelector
        }
        return true
    }
}
