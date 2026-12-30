// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The line for what else is online (A3 §4), at least `size-row` high, and under it, while it is open, the programs it
/// counts. Its button opens them, and so does a click anywhere in the line. A line that names all it counts has no
/// button.
struct GlanceOnlineView: View {
    let online: GlanceOnline
    let isOpen: Bool
    let toggle: (@MainActor () -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: GlanceActorsLayout.rowGap) {
                Text(verbatim: online.line)
                    .sightType(.body)
                    .foregroundStyle(SightColor.ink2)
                    .agentsWrapped()
                    .frameProbe("online.words")
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let toggle {
                    GlanceDisclosureButton(isOpen: isOpen, words: GlanceSpoken.online(isOpen: isOpen), press: toggle)
                        .frameProbe("online.button")
                }
            }
            .padding(.vertical, SightSpacing.space1)
            .padding(.horizontal, GlanceActorsLayout.rowPadding)
            .frame(maxWidth: .infinity, minHeight: SightSize.sizeRow)
            .rowClick("online.row", press: toggle)
            .frameProbe("online.row")
            if isOpen {
                programs
            }
        }
        .padding(.horizontal, GlanceActorsLayout.sectionInset)
        .frameProbe("online")
    }

    private var programs: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(online.programs.enumerated()), id: \.offset) { place, program in
                GlanceProgramRow(program: program, place: place)
            }
            if let more = online.more {
                Text(verbatim: more)
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink3)
                    .agentsWrapped()
                    .frame(minHeight: SightSize.sizeRowCompact)
                    .frameProbe("online.more")
            }
        }
        .padding(.horizontal, GlanceActorsLayout.rowPadding)
        .padding(.bottom, GlanceActorsLayout.sectionInset)
    }
}

/// A program of the list: the neutral tile, since it is neither an agent nor a bot, its name cut at its end with the
/// whole in the help tag, the mark beside it where it is an app with an agent inside, and under it what tells it apart,
/// which wraps. One element for VoiceOver. The mark has a help tag of its own, so the name's is then the name's alone.
struct GlanceProgramRow: View {
    let program: GlanceOnline.Program
    let place: Int

    var body: some View {
        HStack(spacing: GlanceActorsLayout.rowGap) {
            AgentTile(kind: .neutral, size: .small)
                .frameProbe("program.\(place).tile")
            VStack(alignment: .leading, spacing: 0) {
                if program.hasAgentInside {
                    HStack(spacing: AgentsLayout.nameChipGap) {
                        name
                            .helpTag(GlanceSpoken.help(program))
                        AgentInsideChip()
                            .frameProbe("program.\(place).chip")
                    }
                } else {
                    name
                }
                if let detail = program.detail {
                    Text(verbatim: detail)
                        .sightType(.caption)
                        .foregroundStyle(SightColor.ink2)
                        .agentsWrapped()
                        .frameProbe("program.\(place).detail")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, SightSpacing.space0_5)
        .frame(maxWidth: .infinity, minHeight: SightSize.sizeRowCompact)
        .contentShape(Rectangle())
        .frameProbe("program.\(place)")
        .accessibilityElement(children: .ignore)
        .spoken(GlanceSpoken.program(program))
        .helpTag(program.hasAgentInside ? nil : GlanceSpoken.help(program))
    }

    private var name: some View {
        Text(program.name.drawn(.body))
            .sightType(.body)
            .foregroundStyle(SightColor.ink)
            .lineLimit(1)
            .truncationMode(.tail)
            .frameProbe("program.\(place).name")
    }
}
