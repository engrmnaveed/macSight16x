// SPDX-License-Identifier: Apache-2.0

public extension ObservedString {
    /// Shown in place of observed text that has nothing left to show: empty, or made only of characters
    /// `displayText` takes out or turns into spaces.
    static let displayPlaceholder = "No readable name"

    /// The text as it may be shown on screen or in a notification. For display only: never build anything else
    /// from it.
    ///
    /// Exactly:
    /// - Line breaks and tabs become a space: U+0009 to U+000D, U+0085, U+2028 and U+2029.
    /// - Other control characters (general category Cc) are taken out.
    /// - The characters that set or override the direction of text are taken out: U+061C, U+200E, U+200F,
    ///   U+202A to U+202E and U+2066 to U+2069.
    /// - Everything else is kept as it is, including letters, marks, emoji and the joiners inside emoji.
    /// - If nothing but spaces is left, the result is `displayPlaceholder`, never an empty string.
    ///
    /// A direction override could make a name read as something it is not ("exe.txt" shown as "txt.exe"), and a
    /// line break could push the rest of a row out of view.
    var displayText: String {
        var kept = String.UnicodeScalarView()
        for scalar in untrusted.unicodeScalars {
            if Self.displayBreaks.contains(scalar.value) {
                kept.append(" ")
            } else if scalar.properties.generalCategory != .control,
                      !Self.directionControls.contains(scalar.value)
            {
                kept.append(scalar)
            }
        }
        return kept.allSatisfy { $0 == " " } ? Self.displayPlaceholder : String(kept)
    }
}

extension ObservedString {
    /// Line breaks and tabs, shown as a space.
    static let displayBreaks: Set<UInt32> = [0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x85, 0x2028, 0x2029]

    /// The characters that set or override the direction of text: marks, embeddings, overrides and isolates.
    static let directionControls: Set<UInt32> = [
        0x061C, 0x200E, 0x200F, 0x202A, 0x202B, 0x202C, 0x202D, 0x202E, 0x2066, 0x2067, 0x2068, 0x2069,
    ]
}
