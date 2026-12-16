// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The mark beside a line (B3: `.app.s20`; design system §7): a 20 pt tile that says what kind of actor the line is
/// about. An agent's or a bot's is `accent-soft` with a glyph in `ink` and a badge in `accent` at its corner, a
/// four-point spark for an agent and a loop for a bot; anything else's is `surface-3` with a 1 pt inset `line` and a
/// glyph in `ink-2`: a gear for macOS, and one neutral glyph for an app, a program or an actor not known, until app
/// icons are drawn (M2-12). With Increase Contrast an agent's or a bot's tile gains a 1 pt `line-strong` outline
/// (tokens.json, `increaseContrast.rules`). The kind is never told by color alone: the badge's shape says it.
///
/// On a selected row of the 4× table, which is drawn on `accent-soft`, an agent's or a bot's tile is `surface-1`, so it
/// stays apart from the row's fill (B4: the selected row's `.app` on `--surface-1`).
///
/// Hidden from VoiceOver: the line's sentence names the actor.
struct ActivityActorMark: View {
    let actor: ActivityLine.Actor
    /// A glyph in place of the actor's, for a line that is about no actor: a gap's ellipsis.
    var symbol: String?
    /// Whether the mark stands on a selected row's `accent-soft`.
    var isOnSelection = false

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.sightIncreasedContrast) private var contrastOverride

    /// The SF Symbols the mark draws. The neutral glyph and the badges are proposals for design (views.md §13.5).
    enum Symbol {
        static let neutral = "app.dashed"
        static let system = "gearshape"
        static let agentBadge = "sparkle"
        static let botBadge = "arrow.clockwise"
        /// A gap in what Sight could see (views.md §13.8), on the neutral tile.
        static let gap = "ellipsis"
    }

    private var isAgent: Bool {
        actor == .agent || actor == .bot
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: ActivityLayout.tileRadius, style: .continuous)
        let stronger = contrastOverride ?? (contrast == .increased)
        Image(systemName: symbol ?? (actor == .system ? Symbol.system : Symbol.neutral))
            .font(.system(size: ActivityLayout.tileGlyph))
            .foregroundStyle(isAgent ? SightColor.ink : SightColor.ink2)
            .frame(width: ActivityLayout.tile, height: ActivityLayout.tile)
            .background { shape.fill(Self.fill(isAgent: isAgent, isOnSelection: isOnSelection)) }
            .overlay {
                if !isAgent {
                    shape.strokeBorder(SightColor.line, lineWidth: HairlineDivider.width)
                } else if stronger {
                    shape.strokeBorder(SightColor.lineStrong, lineWidth: HairlineDivider.width)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if isAgent {
                    badge
                        .offset(x: ActivityLayout.badgeOverhang, y: ActivityLayout.badgeOverhang)
                }
            }
            .accessibilityHidden(true)
    }

    /// The tile's fill: `accent-soft` for an agent or a bot, `surface-1` on a selected row, `surface-3` for any other.
    static func fill(isAgent: Bool, isOnSelection: Bool) -> Color {
        guard isAgent else { return SightColor.surface3 }
        return isOnSelection ? SightColor.surface1 : SightColor.accentSoft
    }

    /// The badge: a `surface-1` circle, the card's own fill, with the glyph in `accent`.
    private var badge: some View {
        Image(systemName: actor == .bot ? Symbol.botBadge : Symbol.agentBadge)
            .font(.system(size: ActivityLayout.badgeGlyph, weight: .bold))
            .foregroundStyle(SightColor.accent)
            .frame(width: ActivityLayout.badge, height: ActivityLayout.badge)
            .background { Circle().fill(SightColor.surface1) }
    }
}
