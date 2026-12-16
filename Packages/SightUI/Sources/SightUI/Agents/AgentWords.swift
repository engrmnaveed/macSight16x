// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The words of one cell of the Agents list (B6, F3; docs/engineering/views.md §14.4) as drawn and as spoken: the
/// styled reading's text with each name set apart, and the plain reading's text for VoiceOver.
///
/// `SightUI` words nothing. `SightExplain` makes both readings of a sentence once, off the main actor, and the page
/// carries them with the places of the names as offsets in the styled text's Unicode scalars, as `ActivityCellText`
/// does. Each name is drawn in a style of its own from its place, never found by searching the text, and the text is
/// shown as it is, never read as a localized key or as Markdown: a name is untrusted text (CLAUDE.md, hard rule 4).
/// A row's spoken label is its cells' plain readings in order, so a project named "Idle 3 h" cannot read as a state.
///
/// A cell is set in `body` in one place and in `caption` in another (a project is `body` in the list and `caption` in a
/// compact row), and a name keeps its type's size at the name's weight, so both drawn forms are built once, when the
/// words are made, and a view picks one by `drawn(_:)`. Printing one shows nothing of its words.
public struct AgentWords: Sendable, Hashable {
    /// The type a cell's words are set in, which a name in it keeps but for its weight.
    public enum Style: Sendable, Hashable, CaseIterable {
        /// `body` (or `body-strong`, for a name cell): most cells.
        case body
        /// `caption`: the lines under a name, a project's sub-line and the compact rows' words.
        case caption
    }

    /// The words as VoiceOver reads them: the plain reading's text.
    public let spoken: String

    /// How many names the drawn text sets apart, so a view and a test need not read the runs to know.
    public let nameCount: Int

    private let body: AttributedString
    private let caption: AttributedString

    /// Makes the words of a cell, building the drawn text once. Isolated to no actor, so a page is made where it is
    /// worded.
    ///
    /// - Parameters:
    ///   - text: The styled reading's text.
    ///   - names: Where each name stands in `text`, as offsets in its Unicode scalars, in the order of the text. A
    ///     range that is empty, runs past the text, or starts before the end of the one before is left out, so the
    ///     ranges given cannot overlap or run outside the text; `SightExplain`'s readings never give one.
    ///   - spoken: The plain reading's text.
    public init(text: String, names: [Range<Int>], spoken: String) {
        let kept = ActivityLine.kept(names, scalarCount: text.unicodeScalars.count)
        body = ActivityLine.drawn(text, names: kept, lead: nil, nameFont: Self.nameFont(.body))
        caption = ActivityLine.drawn(text, names: kept, lead: nil, nameFont: Self.nameFont(.caption))
        self.spoken = spoken
        nameCount = kept.count
    }

    /// Makes the words of a cell that names nothing observed: a fixed word or a sentence of figures. Both readings
    /// are the text.
    public init(plain text: String) {
        self.init(text: text, names: [], spoken: text)
    }

    /// Makes the words of a cell that is one name, the whole text: an actor's name or a program's. The plain reading
    /// is the text unless one is given.
    public init(name: String, spoken: String? = nil) {
        self.init(
            text: name,
            names: name.isEmpty ? [] : [0 ..< name.unicodeScalars.count],
            spoken: spoken ?? name
        )
    }

    /// The words as drawn in a cell of a style: the styled reading's text, each name in the name's style for the type.
    public func drawn(_ style: Style) -> AttributedString {
        switch style {
        case .body: body
        case .caption: caption
        }
    }

    /// The font of a name in a cell of a style: the cell's type at the name's weight (the lead's ruling D5 on M2-11:
    /// every name at body-strong's weight). In a `body` cell it is `ActivityStyle.name` itself; in a `caption` cell it
    /// is `caption` at that weight, which no token is (views.md §14.4, sizes and styles that are not tokens).
    static func nameFont(_ style: Style) -> Font {
        switch style {
        case .body: ActivityStyle.name.font
        case .caption: TypeStyle.caption.font.weight(ActivityStyle.name.weight.fontWeight)
        }
    }
}

extension AgentWords: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A placeholder. The words are never printed.
    public var description: String {
        "<words>"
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
