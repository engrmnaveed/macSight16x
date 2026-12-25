// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The words of one cell of the 4× table (B4; views.md §13.10) as drawn and as spoken: the styled reading's text, each
/// name in the name's style for the cell's type, and the plain reading's text for VoiceOver.
///
/// As a timeline line's, its text is built once, where the row is made, from the places of the names the reading
/// gives, never found by searching the text, and it is shown as it is, never read as a localized key or as Markdown.
/// Printing one shows nothing of its words.
public struct ActivityCellText: Sendable, Hashable {
    /// The type a cell's words are set in, which a name in it keeps but for its weight.
    public enum Style: Sendable, Hashable, CaseIterable {
        /// `body`, as most cells are.
        case body
        /// `data-small`, the destination's host or address beneath its title (B4: `.t-data-s`).
        case dataSmall
        /// `data`, the host or address in the detail strip's Host field (B4: `.t-data`).
        case data
        /// `caption`, the smaller line under a value in the connection inspector (B10: `.t-caption`).
        case caption
        /// `title`, the one sentence of the hold prompt (C1: `.t-title`).
        case title
        /// `heading`, what a sheet of Settings asks.
        case heading
    }

    /// The words as drawn: the styled reading's text, each name in its style.
    public let text: AttributedString

    /// The words as VoiceOver reads them: the plain reading's text.
    public let spoken: String

    /// The styled reading's text, which an order by name compares (`ActivitySort`). It is never searched.
    let order: String

    /// Makes a cell's words, building the drawn text once. Isolated to no actor, so it is made where the row is.
    ///
    /// - Parameters:
    ///   - text: The styled reading's text.
    ///   - names: Where each name stands in `text`, as offsets in its Unicode scalars, in the order of the text. A
    ///     range that is empty, runs past the text, or starts before the end of the one before is left out.
    ///   - spoken: The plain reading's text.
    ///   - style: The type the cell is set in.
    public init(text: String, names: [Range<Int>], spoken: String, style: Style = .body) {
        let kept = ActivityLine.kept(names, scalarCount: text.unicodeScalars.count)
        self.text = ActivityLine.drawn(text, names: kept, lead: nil, nameFont: ActivityStyle.nameFont(style))
        self.spoken = spoken
        order = text
    }
}

extension ActivityCellText: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A placeholder. The words are never printed.
    public var description: String {
        "<cell>"
    }

    /// A placeholder. The words are never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping a cell does not print its words.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
