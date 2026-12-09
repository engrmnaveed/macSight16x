// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

public extension ObservedString {
    /// The text as it may be shown on screen: control characters and the characters that change the direction of
    /// text are taken out, and line and paragraph breaks become spaces.
    ///
    /// A name read from the system (a volume, an interface, a process) is untrusted. A direction override could make
    /// it read differently from what it is ("exe.txt" shown as "txt.exe"), and a line break could push the rest of a
    /// row out of view. Letters, marks, emoji and the joiners inside emoji are kept. The result is for display only:
    /// never build anything else from it.
    var displayText: String {
        var kept = String.UnicodeScalarView()
        for scalar in untrusted.unicodeScalars {
            if Self.breaks.contains(scalar.value) {
                kept.append(" ")
            } else if !Self.isRemoved(scalar) {
                kept.append(scalar)
            }
        }
        return String(kept)
    }
}

extension ObservedString {
    /// Line feed, carriage return, tab and the other separators that would break a line: shown as a space.
    static let breaks: Set<UInt32> = [0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x85, 0x2028, 0x2029]

    /// The characters that set or override the direction of text: marks, embeddings, overrides and isolates.
    static let directionControls: Set<UInt32> = [
        0x061C, 0x200E, 0x200F, 0x202A, 0x202B, 0x202C, 0x202D, 0x202E, 0x2066, 0x2067, 0x2068, 0x2069,
    ]

    static func isRemoved(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.generalCategory == .control || directionControls.contains(scalar.value)
    }
}

/// Observed text on screen, as plain text: `ObservedString.displayText`, never interpreted as markup or a format.
public struct ObservedText: View {
    private let text: ObservedString

    /// Shows observed text.
    public init(_ text: ObservedString) {
        self.text = text
    }

    public var body: some View {
        Text(verbatim: text.displayText)
    }
}
