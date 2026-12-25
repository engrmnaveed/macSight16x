// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// What stands under the vitals in Glance (A3 §3, §4; F1): the agents that are active and what else is online, or the
/// state in their place. With nothing to show there is no region, so no empty band is drawn.
///
/// It holds no state: which part is open is in the value, and a press is only reported (`GlanceActorActions`).
///
/// The vitals beside it change each second and the agents seldom do, so it is built again only when what it shows
/// changes, or when a control comes or goes (`Equatable`). The callbacks themselves are not compared: they are the
/// panel's, made once.
struct GlanceActorsRegion: View, Equatable {
    private let actors: GlanceActors
    private let actions: GlanceActorActions

    @Environment(\.dropdownBuilds) private var builds

    /// Makes the region, or `nil` when there is nothing to show.
    init?(_ actors: GlanceActors, actions: GlanceActorActions) {
        if case let .listed(list) = actors, list.isEmpty {
            return nil
        }
        self.actors = actors
        self.actions = actions
    }

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.actors == rhs.actors && lhs.actions.controls == rhs.actions.controls
    }

    var body: some View {
        builds?.count(.actors)
        return Group {
            switch actors {
            case let .loading(heading): GlanceActorsSkeleton(heading: heading)
            case let .empty(sentence): GlanceEmptyView(sentence: sentence)
            case let .unavailable(sentence): GlanceUnavailableView(sentence: sentence)
            case let .listed(list): GlanceActorListView(list: list, actions: actions)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SightColor.surface1)
    }
}

/// The agents that are active, a line for those with no row, what else is online, and why less may be shown than there
/// is (A3 §3, §4; F1, Very little and Very much).
struct GlanceActorListView: View {
    let list: GlanceActorList
    let actions: GlanceActorActions

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if hasActive {
                active
            }
            if let online = list.online {
                if hasActive {
                    HairlineDivider()
                        .frameProbe("online.divider")
                }
                GlanceOnlineView(online: online, isOpen: list.isOnlineOpen, toggle: actions.toggle(online))
            }
            if let notice = list.notice {
                AgentsNoticeLine(text: notice, inset: GlanceActorsLayout.edge)
                    .padding(.vertical, SightSpacing.space2)
            }
        }
    }

    private var hasActive: Bool {
        !list.rows.isEmpty || list.more != nil
    }

    /// The heading, up to four rows, and the line for the rest.
    private var active: some View {
        VStack(alignment: .leading, spacing: 0) {
            GlanceHeadingLine(heading: list.heading)
            ForEach(Array(list.rows.enumerated()), id: \.element.id) { place, row in
                GlanceActorRowView(row: row, place: place, places: list.places(of: row), actions: actions)
            }
            if let more = list.more {
                GlanceMoreRow(words: more, openAgents: actions.openAgents)
            }
        }
        .padding(.horizontal, GlanceActorsLayout.sectionInset)
        .padding(.bottom, GlanceActorsLayout.sectionInset)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(list.heading.words)
        .frameProbe("active")
    }
}

/// "Active now", over the rows (A3: `h3.lbl`): `caption` at weight 600 in `ink-3`, its line 4 above the first row.
struct GlanceHeadingLine: View {
    let heading: GlanceActorsHeading

    var body: some View {
        Text(verbatim: heading.words)
            .networkType(.caption, weight: NetworkStyle.label)
            .foregroundStyle(SightColor.ink3)
            .frameProbe("active.heading")
            .padding(.horizontal, GlanceActorsLayout.rowPadding)
            .padding(.bottom, SightSpacing.space1)
            .frame(minHeight: SightSize.sizeRowCompact, alignment: .bottomLeading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The line for the agents and bots with no row, "5 more agents and 3 bots" (F1, Very much), and a button that opens
/// the window at Agents, where there is a window to open, as does a click anywhere in the line. The Now page's card has
/// it too, with the room of its own rows at the sides and the card's outline.
struct GlanceMoreRow: View {
    let words: String
    let openAgents: (@MainActor () -> Void)?
    var inset = GlanceActorsLayout.rowPadding
    var shape = RowShape.row

    var body: some View {
        HStack(spacing: GlanceActorsLayout.rowGap) {
            Text(verbatim: words)
                .sightType(.body)
                .foregroundStyle(SightColor.ink)
                .agentsWrapped()
                .frameProbe("more.words")
                .frame(maxWidth: .infinity, alignment: .leading)
            if let openAgents {
                Button(action: openAgents) {
                    Image(systemName: "chevron.right")
                        .font(TypeStyle.caption.font)
                }
                .buttonStyle(.sightQuietGlyph)
                .accessibilityLabel(GlanceText.openAgents)
                .frameProbe("more.button")
            }
        }
        .padding(.vertical, SightSpacing.space1)
        .padding(.horizontal, inset)
        .frame(maxWidth: .infinity, minHeight: SightSize.sizeRow)
        .rowClick("more", shape: shape, press: openAgents)
        .frameProbe("more")
    }
}

/// The button that opens a part of Glance in place, or closes it (A3): a chevron, down while the part is closed and up
/// while it is open, as in a dropdown's top users.
struct GlanceDisclosureButton: View {
    let isOpen: Bool
    let words: SpokenElement
    let press: @MainActor () -> Void

    var body: some View {
        Button(action: press) {
            Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                .font(TypeStyle.caption.font)
        }
        .buttonStyle(.sightQuietGlyph)
        .spoken(words)
    }
}
