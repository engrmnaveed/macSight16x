// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// An agent's or a bot's row in Glance (A3 §3), at least `size-row-2` high: its tile, its name with its project beside
/// it, what it is doing under them, and a button that opens the places it reached the most in place. A click anywhere
/// in the row does what the button does; one on a place under it does nothing.
///
/// The name and the project share one line, cut at its end, with both whole in the help tag. What it is doing can hold
/// a figure or an address, so it wraps and is never cut, and the row grows. The words are one element for VoiceOver and
/// the button is another.
struct GlanceActorRowView: View {
    let row: GlanceActorRow
    let place: Int
    /// The places of the row, while it is open.
    let places: GlancePlaces?
    let actions: GlanceActorActions

    var body: some View {
        let toggle = actions.toggle(row)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: GlanceActorsLayout.rowGap) {
                words
                if let toggle, let opens = row.opens {
                    GlanceDisclosureButton(
                        isOpen: places != nil,
                        words: GlanceSpoken.disclosure(opens, isOpen: places != nil),
                        press: toggle
                    )
                    .frameProbe("row.\(place).button")
                }
            }
            .padding(.horizontal, GlanceActorsLayout.rowPadding)
            .frame(maxWidth: .infinity, minHeight: SightSize.sizeRow2)
            .rowClick("row.\(place)", press: toggle)
            .frameProbe("row.\(place)")
            if let places {
                GlancePlacesView(places: places, openAgents: actions.openAgents)
                    .padding(.leading, GlanceActorsLayout.placesIndent)
                    .padding([.trailing, .bottom], GlanceActorsLayout.rowPadding)
                    .frameProbe("row.\(place).places")
            }
        }
    }

    private var words: some View {
        HStack(spacing: GlanceActorsLayout.rowGap) {
            GlanceActorTile(kind: row.kind.tile)
                .frameProbe("row.\(place).tile")
            VStack(alignment: .leading, spacing: 0) {
                Text(Self.title(row))
                    .sightType(.body)
                    .foregroundStyle(SightColor.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frameProbe("row.\(place).name")
                if let line = row.line {
                    Text(line.drawn(.caption))
                        .sightType(.caption)
                        .foregroundStyle(SightColor.ink2)
                        .agentsWrapped()
                        .frameProbe("row.\(place).line")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, SightSpacing.space1)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .spoken(GlanceSpoken.row(row))
        .help(Text(verbatim: GlanceSpoken.help(row)))
    }

    /// The line of the name: the name, a space, then the project in `caption` and `ink-3` (A3).
    nonisolated static func title(_ row: GlanceActorRow) -> AttributedString {
        var line = row.name.drawn(.body)
        guard let project = row.project else { return line }
        var rest = project.drawn(.caption)
        for run in rest.runs where run.font == nil {
            rest[run.range].font = TypeStyle.caption.font
        }
        rest.foregroundColor = SightColor.ink3
        line.append(AttributedString(" "))
        line.append(rest)
        return line
    }
}

/// The tile of a row, its badge cut out in the color the row has: its tint, while the row is under the pointer.
private struct GlanceActorTile: View {
    let kind: AgentTile.Kind

    @Environment(\.isOnTint) private var isOnTint

    var body: some View {
        AgentTile(kind: kind, under: isOnTint ? SightColor.surface3 : SightColor.surface1)
    }
}

extension GlanceActorRow.Kind {
    /// The tile a row of this kind draws. Both take the accent: they are an agent and a bot.
    var tile: AgentTile.Kind {
        switch self {
        case .agent: .agent
        case .bot: .bot
        }
    }
}
