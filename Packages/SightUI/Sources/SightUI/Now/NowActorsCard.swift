// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The agents and bots that run (B1): the heading over a card of up to four rows, a hairline between them, and one
/// line for the rest with a button to Agents, where there is a window to turn; a click anywhere in that line does the
/// same, as in Glance.
struct NowActorsCard: View {
    let list: NowActorList
    let openAgents: (@MainActor () -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: NowLayout.headingGap) {
            NowHeadingLine(words: list.heading.words)
                .frameProbe("actors.heading")
            VStack(spacing: 0) {
                ForEach(Array(list.rows.enumerated()), id: \.element.id) { place, row in
                    if place > 0 {
                        HairlineDivider()
                            .frameProbe("row.\(place).line")
                    }
                    NowActorRowView(row: row, place: place)
                }
                if let more = list.more {
                    if !list.rows.isEmpty {
                        HairlineDivider()
                    }
                    GlanceMoreRow(
                        words: more, openAgents: openAgents, inset: NowLayout.rowPadding.leading,
                        shape: .lastInCard(isOnly: list.rows.isEmpty)
                    )
                }
            }
            .systemCard()
            .frameProbe("card")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(list.heading.words)
        .frameProbe("actors")
    }
}

/// An agent's or a bot's row (B1): its tile, its name in `body-strong` with its project and how long it has run beside
/// it, its sentence, and what it reached.
///
/// The three share one line (`NowTitleLine`). How long it has run is never cut: a length that lost its "at least" or
/// its hours would read as another one. The project gives way to it first, and then the name, each cut at its end and
/// whole in the help tag. The other two lines can hold a figure or an address, so they wrap and the row grows. One
/// element for VoiceOver.
struct NowActorRowView: View {
    let row: NowActorRow
    let place: Int

    var body: some View {
        HStack(spacing: NowLayout.rowGap) {
            AgentTile(kind: row.kind.tile, size: .sheet)
                .frameProbe("row.\(place).tile")
            VStack(alignment: .leading, spacing: NowLayout.lineGap) {
                title
                if let line = row.line {
                    Text(line.drawn(.body))
                        .sightType(.body)
                        .foregroundStyle(SightColor.ink2)
                        .agentsWrapped()
                        .frameProbe("row.\(place).sentence")
                }
                if let places = row.places {
                    Text(places.drawn(.caption))
                        .sightType(.caption)
                        .foregroundStyle(SightColor.ink3)
                        .agentsWrapped()
                        .frameProbe("row.\(place).places")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frameProbe("row.\(place).words")
        }
        .padding(NowLayout.rowPadding)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .spoken(NowSpoken.row(row))
        .help(Text(verbatim: NowSpoken.help(row)))
        .frameProbe("row.\(place)")
    }

    private var title: some View {
        NowTitleLine {
            Text(row.name.drawn(.body))
                .sightType(.bodyStrong)
                .foregroundStyle(SightColor.ink)
                .lineLimit(1)
                .truncationMode(.tail)
                .frameProbe("row.\(place).name")
                .titlePart(.name)
            if let project = row.project {
                Text(project.drawn(.caption))
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink3)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frameProbe("row.\(place).project")
                    .titlePart(.project)
            }
            if let length = NowSpoken.length(row) {
                Text(verbatim: length)
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink3)
                    .fixedSize()
                    .frameProbe("row.\(place).length")
                    .titlePart(.length)
            }
        }
    }
}
