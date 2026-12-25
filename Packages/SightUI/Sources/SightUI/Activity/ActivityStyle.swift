// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// How the activity timeline sets a name apart from the words around it (views.md §12.3, §13.5).
///
/// Every name a sentence gives a place for (the actor, an agent, a tool, a project, a destination) is drawn in one
/// style, from this one constant, so that a name cannot pass its words off as the sentence's, whatever its characters.
enum ActivityStyle {
    /// The sentence a name sits in: `body` (B3's `.ln`).
    static let sentence = TypeStyle.body

    /// A name: body-strong, the body's size and line height at weight 600 (the lead's ruling D5 on M2-11). A proposal,
    /// for the owner to see on screen: no frame draws a name's style.
    static let name = TypeStyle.bodyStrong

    /// The type of a 4× cell's words (B4): `body`, `data-small` for the destination's host beneath its title, or
    /// `data` for the host in the detail strip; `caption` for the smaller lines of the connection inspector (B10);
    /// `title` for the hold prompt's sentence (C1), and `heading` for a question of Settings.
    static func cell(_ style: ActivityCellText.Style) -> TypeStyle {
        switch style {
        case .body: .body
        case .dataSmall: .dataSmall
        case .data: .data
        case .caption: .caption
        case .title: .title
        case .heading: .heading
        }
    }

    /// The weight of a name in `title` and `heading`, which are at a name's weight themselves: heavier than the words
    /// around it.
    static let nameInTitle = Font.Weight.heavy

    /// The font of a name in a 4× cell: the cell's type at the name's weight (ruling D5: every name at body-strong's
    /// weight). In a `body` cell it is `name` itself; under the destination's title it is `data-small` at that weight,
    /// and in the detail strip's Host `data` at that weight, so a host keeps the frame's monospaced type and is set
    /// apart from "and 2 more" beside it. No token pairs `data-small`, `data` or `caption` with weight 600, so those
    /// are the name styles that are not a token's own (views.md §13.10, §13.11, §15.8). In `title` it is `nameInTitle`.
    static func nameFont(_ style: ActivityCellText.Style) -> Font {
        switch style {
        case .body: name.font
        case .dataSmall: TypeStyle.dataSmall.font.weight(name.weight.fontWeight)
        case .data: TypeStyle.data.font.weight(name.weight.fontWeight)
        case .caption: TypeStyle.caption.font.weight(name.weight.fontWeight)
        case .title: TypeStyle.title.font.weight(nameInTitle)
        case .heading: TypeStyle.heading.font.weight(nameInTitle)
        }
    }
}

/// How a line's lead word says what makes it worth a look (B3: `.t-strong.c-notice`, `.c-warn`, `.c-danger`, each
/// with its glyph, `.g.note`, `.g.pause`, `.g.stop`; views.md §13.8). The one place the lead's style, color and glyph
/// come from.
///
/// The word is set at weight 600 in the notice's status color, the glyph before it in the same color, so a lead is
/// never told by color alone: the word says it, and the glyph's shape too. The status colors have no Increase Contrast
/// variant (decision #6f, X3): with Increase Contrast the lead keeps its color, and weight 600 is what stands in.
enum ActivityLead {
    /// The lead word's type: body-strong, `body` at weight 600 (B3: `.t-strong`).
    static let style = TypeStyle.bodyStrong

    /// The lead's color: `notice` for New, `warn` for Held, `danger` for Stopped (design system §4).
    static func color(_ notice: ActivityLine.Notice) -> Color {
        switch notice {
        case .new: SightColor.notice
        case .held: SightColor.warn
        case .stopped: SightColor.danger
        }
    }

    /// The SF Symbol drawn before the word, after the frames' glyphs: a ring with a dot for New (`.g.note`), two bars
    /// for Held (`.g.pause`), an octagon for Stopped (`.g.stop`).
    static func symbol(_ notice: ActivityLine.Notice) -> String {
        switch notice {
        case .new: "smallcircle.filled.circle"
        case .held: "pause.fill"
        case .stopped: "octagon.fill"
        }
    }
}
