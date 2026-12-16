// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// F3's Very much: the filter in force and how many it keeps, then compact rows in groups ("Working 6 of 9", "Idle
/// 22 of 31") under headers that stick while the rows scroll, bounded to `AgentsPage.rowsShown` rows with "Show all"
/// for the rest, drawn lazily (views.md §14.4). The Offline banner stands above them, and a notice, one line, under
/// the card.
///
/// A group closes and opens from its header, and stays closed by its title, not by its place, so a page that comes
/// again with the groups in another order keeps the same ones closed. A closed group draws no row and counts toward no
/// bound. The filter's field is drawn only where the page gives the text in force, and its clear button only where the
/// window gives a way to clear it. A filter that keeps no group keeps its field and its count and says that nothing
/// matches (the lead's ruling G1).
struct AgentsCrowdView: View {
    let crowd: AgentsCrowd
    let actions: AgentsActions

    @Environment(\.agentsScrolls) private var scrolls
    @Environment(\.sightFormatter) private var formatter
    @State private var closed: Set<String>
    @State private var showsAll: Bool

    /// Makes the view; the groups closed (by title) and whether every row is drawn are what a preview or a test starts
    /// from.
    init(crowd: AgentsCrowd, actions: AgentsActions, closed: Set<String> = [], showsAll: Bool = false) {
        self.crowd = crowd
        self.actions = actions
        _closed = State(initialValue: closed)
        _showsAll = State(initialValue: showsAll)
    }

    var body: some View {
        let counts = crowd.groups.map { closed.contains($0.title) ? 0 : $0.rows.count }
        let shown = AgentsBounds.shown(counts: counts, showsAll: showsAll)
        let page = VStack(alignment: .leading, spacing: SightSpacing.space3) {
            if crowd.isOffline {
                AgentsBanner(text: SystemText.offline)
                    .frameProbe("offline")
            }
            filterLine
            if crowd.groups.isEmpty {
                Text(verbatim: AgentsText.noMatch)
                    .sightType(.body)
                    .foregroundStyle(SightColor.ink2)
                    .frameProbe("noMatch")
            } else {
                card(shown)
            }
            if shown.hasMore {
                Button {
                    showsAll = true
                } label: {
                    Text(verbatim: AgentsText.showAll(formatter.count(counts.reduce(0, +))))
                }
                .buttonStyle(.sightPlain)
                .frameProbe("showAll")
            }
            if let notice = crowd.notice {
                AgentsNoticeLine(text: notice)
            }
        }
        .padding(WindowLayout.contentInsets)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        if scrolls {
            ScrollView(.vertical) { page }
                .scrollBounceBehavior(.basedOnSize)
        } else {
            page
        }
    }

    /// The filter field with its clear button, and how many it keeps, on one line (F3: `.field` and `.t-caption.ink2`);
    /// with no filter in force the count stands alone.
    private var filterLine: some View {
        HStack(spacing: SightSpacing.space3) {
            if let filter = crowd.filter {
                HStack(spacing: SightSpacing.space2) {
                    Text(verbatim: filter)
                        .sightType(.body)
                        .foregroundStyle(SightColor.ink)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frameProbe("filter.text")
                    if let clear = actions.clearFilter {
                        Button {
                            clear()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: AgentsLayout.smallGlyph, weight: .semibold))
                                .frame(width: AgentsLayout.clearButton, height: AgentsLayout.clearButton)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(SightColor.ink2)
                        .accessibilityLabel(AgentsText.clearFilter)
                        .frameProbe("filter.clear")
                    }
                }
                .padding(.horizontal, SightSpacing.space2)
                .frame(maxWidth: .infinity, minHeight: SightSize.sizeHit)
                .background(
                    SightColor.surface1,
                    in: RoundedRectangle(cornerRadius: SightRadius.radiusMd, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: SightRadius.radiusMd, style: .continuous)
                        .strokeBorder(SightColor.lineStrong, lineWidth: HairlineDivider.width)
                )
                .accessibilityElement(children: .contain)
                .accessibilityLabel(AgentsText.filter)
                .accessibilityValue(filter)
                .frameProbe("filter")
            }
            Text(verbatim: crowd.count)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink2)
                .lineLimit(1)
                .fixedSize()
                .frame(maxWidth: crowd.filter == nil ? .infinity : nil, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
                .frameProbe("count")
        }
    }

    /// The card of groups: each a header and its rows up to the bound, a line above every row. It is named "filtered"
    /// only while a filter is in force (the lead's ruling G7).
    private func card(_ shown: AgentsBounds.Shown) -> some View {
        let starts = shown.counts.reduce(into: [0]) { $0.append($0[$0.count - 1] + $1) }
        let sections = ForEach(Array(crowd.groups.enumerated()), id: \.offset) { index, group in
            Section {
                ForEach(Array(group.rows.prefix(shown.counts[index]).enumerated()), id: \.element.id) { offset, row in
                    HairlineDivider().frameProbe("crow.\(starts[index] + offset).line")
                    AgentsCrowdRowView(row: row, place: starts[index] + offset, actions: actions)
                }
            } header: {
                AgentsCrowdHeader(group: group, place: index, isOpen: !closed.contains(group.title)) {
                    if closed.contains(group.title) {
                        closed.remove(group.title)
                    } else {
                        closed.insert(group.title)
                    }
                }
            }
        }
        return Group {
            if scrolls {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) { sections }
            } else {
                VStack(alignment: .leading, spacing: 0) { sections }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .systemCard()
        .clipShape(RoundedRectangle(cornerRadius: SightRadius.radiusLg, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(AgentsSpoken.crowdCard(crowd))
        .frameProbe("card")
    }
}

/// A group's header in the crowded form (F3: `.ghead`): `size-row-compact` high on `surface-2`, a chevron, the
/// group's name in `caption` and `ink-3` and how many of the whole it holds, with a hairline above it but for the
/// first. It is opaque, so rows scroll under it where it sticks. The button is the element: it reads the group's
/// title, its count and whether it is open, it is a heading, and pressing it closes and opens the group (the lead's
/// ruling G2: the element and its traits are on the button itself, as `AgentsDisclosureRow` has them, so VoiceOver
/// can press it).
struct AgentsCrowdHeader: View {
    let group: AgentsCrowd.Group
    let place: Int
    let isOpen: Bool
    let toggle: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            if place > 0 {
                HairlineDivider()
            }
            Button(action: toggle) {
                HStack(spacing: SightSpacing.space2) {
                    Image(systemName: isOpen ? "chevron.down" : "chevron.right")
                        .font(.system(size: AgentsLayout.smallGlyph, weight: .semibold))
                        .foregroundStyle(SightColor.ink3)
                        .accessibilityHidden(true)
                    Text(verbatim: group.title)
                        .sightType(.caption)
                        .foregroundStyle(SightColor.ink3)
                        .lineLimit(1)
                    Text(verbatim: group.count)
                        .sightType(.caption)
                        .foregroundStyle(SightColor.ink3)
                        .lineLimit(1)
                        .frameProbe("group.\(place).count")
                    Spacer(minLength: 0)
                }
                .padding(.leading, AgentsLayout.crowdLeading)
                .padding(.trailing, AgentsLayout.crowdTrailing)
                .frame(maxWidth: .infinity, minHeight: SightSize.sizeRowCompact, maxHeight: SightSize.sizeRowCompact)
                .background(SightColor.surface2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .spoken(AgentsSpoken.groupHeader(group, isOpen: isOpen))
            .accessibilityAddTraits(.isHeader)
            .frameProbe("group.\(place)")
        }
    }
}

/// A compact row (F3: `.crow`, `size-row-compact` high at the least): a 20 pt tile, the name in `body-strong` with
/// its project after it in `caption` and `ink-3`, what it is doing in `caption` and `ink-2`, and what it sent at the
/// trailing edge in a column of 84. A possible agent's chip takes the place of its project. One element for
/// VoiceOver, and a button where the window gave `open` and the row is an agent's or a bot's: a possible agent has
/// no session to open (the lead's ruling G5). It has no Pause and no "Tell Sight what this is": a person reaches
/// them by opening the row. The state and what it sent wrap where they do not fit.
struct AgentsCrowdRowView: View {
    let row: AgentRow
    let place: Int
    let actions: AgentsActions

    var body: some View {
        let open = AgentsRowCommands(row: row, actions: actions).open
        let opens = open != nil
        AgentsRowSurface(
            spoken: AgentsSpoken.compact(row),
            open: open,
            minHeight: SightSize.sizeRowCompact,
            help: AgentsSpoken.help(row)
        ) {
            AgentsCrowdLayout {
                AgentTile(kind: row.kind.tile, size: .small)
                    .frameProbe("crow.\(place).tile")
                    .agentsCell(opens: opens)
                nameCell.agentsCell(opens: opens)
                Text(row.state?.drawn(.caption) ?? AttributedString())
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink2)
                    .agentsWrapped()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frameProbe("crow.\(place).state")
                    .agentsCell(opens: opens)
                Text(row.sent?.drawn(.caption) ?? AttributedString())
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink2)
                    .agentsWrapped()
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .frameProbe("crow.\(place).sent")
                    .agentsCell(opens: opens)
            }
            .padding(.leading, AgentsLayout.crowdLeading)
            .padding(.trailing, AgentsLayout.crowdTrailing)
        }
        .frameProbe("crow.\(place)")
    }

    /// The name, then the project after it in the same line, cut at its end together (F3: `<p class="trunc">`).
    @ViewBuilder private var nameCell: some View {
        if row.kind == .possibleAgent {
            HStack(spacing: AgentsLayout.nameChipGap) {
                Text(row.name.drawn(.body))
                    .sightType(.bodyStrong)
                    .foregroundStyle(SightColor.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                AgentsNoticeChip(text: AgentsText.possibleAgent)
                    .frameProbe("crow.\(place).chip")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frameProbe("crow.\(place).name")
        } else {
            HStack(alignment: .firstTextBaseline, spacing: SightSpacing.space1) {
                Text(row.name.drawn(.body))
                    .sightType(.bodyStrong)
                    .foregroundStyle(SightColor.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(1)
                    .frameProbe("crow.\(place).nameText")
                if let project = row.project {
                    Text(project.drawn(.caption))
                        .sightType(.caption)
                        .foregroundStyle(SightColor.ink3)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frameProbe("crow.\(place).project")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frameProbe("crow.\(place).name")
        }
    }
}
