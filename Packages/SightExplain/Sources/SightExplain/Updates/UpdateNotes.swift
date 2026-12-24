// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What changed in a release, as the lines the window shows.
///
/// The text comes with the list of versions. That list is signed, and it still came over the network, so it is shown
/// as text only: no markup in it is read, each line passes `ObservedString.displayText`, and the length has an end.
public struct UpdateNotes: Sendable, Hashable {
    /// The most lines shown.
    public static let lineLimit = 40

    /// The lines in order, none of them empty. The last one is "…" when there was more than is shown.
    public let lines: [String]

    /// The lines of a text as it was read.
    public init(_ text: ObservedString) {
        let readable = text.untrusted.split(whereSeparator: \.isNewline).compactMap { line in
            ObservedString(String(line)).displayText.map(Self.trimmed)
        }
        let isWhole = readable.count <= Self.lineLimit && !text.isTruncated
        lines = readable.prefix(Self.lineLimit) + (isWhole ? [] : ["…"])
    }

    private static func trimmed(_ line: String) -> String {
        let start = line.drop(while: \.isWhitespace)
        return String(start.reversed().drop(while: \.isWhitespace).reversed())
    }
}
