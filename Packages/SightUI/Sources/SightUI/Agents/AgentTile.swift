// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The tile of an agent, a bot or anything else on the Agents screens (B6: `.app`, with `.s20`, `.s36` and `.s48`;
/// design system §7), 20, 28, 36 or 48 pt across: the list's rows, the classify sheet's, a session's header. It reads
/// `ActivityActorMark`'s symbols, so a tile is the same mark at every size, and edits nothing of Activity's.
///
/// An agent's or a bot's is `accent-soft` with a glyph in `ink` and a badge in `accent` on a circle at its corner, a
/// four-point spark for an agent and a loop for a bot, so the kind is never told by color alone. Anything else's is
/// `surface-3` with a 1 pt inset `line` and a glyph in `ink-2`: a gear for macOS, and one neutral glyph for an app, a
/// program or a possible agent, until app icons are drawn (ruling Q1). A possible agent never takes the accent. With
/// Increase Contrast an agent's or a bot's tile gains a 1 pt `line-strong` outline (tokens.json,
/// `increaseContrast.rules`).
///
/// Every proportion is the frame's, of the tile's side: corners 0.24, glyph 0.5, badge 0.5 standing 0.16 past the
/// corner with its glyph at 0.32. Hidden from VoiceOver: the row's words name the actor.
struct AgentTile: View {
    /// What the tile shows.
    enum Kind: Sendable, Hashable, CaseIterable {
        /// An agent: the accent and the spark badge.
        case agent
        /// A bot: the accent and the loop badge.
        case bot
        /// An app, a program or a possible agent: the neutral glyph, no accent.
        case neutral
        /// macOS: a gear.
        case system

        /// Whether the tile is an agent's or a bot's, which is the only thing that takes the accent.
        var isAccented: Bool {
            self == .agent || self == .bot
        }
    }

    let kind: Kind
    var size: AgentsLayout.TileSize = .row
    /// The color the badge's circle takes, the surface the tile stands on (`--under`).
    var under: Color = SightColor.surface1

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.sightIncreasedContrast) private var contrastOverride

    /// The SF Symbol of a kind's glyph, from the one place Activity chooses its marks.
    static func symbol(_ kind: Kind) -> String {
        kind == .system ? ActivityActorMark.Symbol.system : ActivityActorMark.Symbol.neutral
    }

    /// The SF Symbol of a kind's badge, or `nil` where it has none.
    static func badge(_ kind: Kind) -> String? {
        switch kind {
        case .agent: ActivityActorMark.Symbol.agentBadge
        case .bot: ActivityActorMark.Symbol.botBadge
        case .neutral, .system: nil
        }
    }

    var body: some View {
        let side = size.rawValue
        let shape = RoundedRectangle(cornerRadius: side * AgentsLayout.tileRadius, style: .continuous)
        let stronger = contrastOverride ?? (contrast == .increased)
        Image(systemName: Self.symbol(kind))
            .font(.system(size: side * AgentsLayout.tileGlyph))
            .foregroundStyle(kind.isAccented ? SightColor.ink : SightColor.ink2)
            .frame(width: side, height: side)
            .background { shape.fill(kind.isAccented ? SightColor.accentSoft : SightColor.surface3) }
            .overlay {
                if !kind.isAccented {
                    shape.strokeBorder(SightColor.line, lineWidth: HairlineDivider.width)
                } else if stronger {
                    shape.strokeBorder(SightColor.lineStrong, lineWidth: HairlineDivider.width)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if let badge = Self.badge(kind) {
                    Image(systemName: badge)
                        .font(.system(size: side * AgentsLayout.badgeGlyph, weight: .bold))
                        .foregroundStyle(SightColor.accent)
                        .frame(width: side * AgentsLayout.badge, height: side * AgentsLayout.badge)
                        .background { Circle().fill(under) }
                        .offset(x: side * AgentsLayout.badgeOverhang, y: side * AgentsLayout.badgeOverhang)
                }
            }
            .accessibilityHidden(true)
    }
}

extension AgentRow.Kind {
    /// The tile a row of this kind draws: accent for an agent and a bot, the neutral tile for a possible agent.
    var tile: AgentTile.Kind {
        switch self {
        case .agent: .agent
        case .bot: .bot
        case .possibleAgent: .neutral
        }
    }
}
