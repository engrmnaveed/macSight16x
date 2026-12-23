// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// The card of everything else (B6: "Everything else"): one disclosure row for Apps and one for macOS, each with its
/// title, its one-line summary and, when it has any, the rows it opens in place. The Apps row draws no stack of app
/// icons (ruling Q1); macOS keeps its gear, the system's own mark.
///
/// A row that has no entry has no chevron and is no button: a control with nothing to do is not shown. An open row
/// shows its entries as one-line rows with the neutral tile, a line above them when it has one (the browsers' line),
/// and at most `AgentsPage.rowsShown` of them before "Show all", the rest drawn lazily when asked for.
struct AgentsOthersCard: View {
    let groups: [AgentsGroup]
    @State private var open: Set<AgentsGroup.Kind>
    @State private var showsAll: Set<AgentsGroup.Kind> = []

    init(groups: [AgentsGroup], initiallyOpen: Set<AgentsGroup.Kind> = []) {
        self.groups = groups
        _open = State(initialValue: initiallyOpen)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(groups.enumerated()), id: \.element.id) { place, group in
                AgentsDisclosureRow(group: group, place: place, isOpen: open.contains(group.kind)) {
                    if open.contains(group.kind) {
                        open.remove(group.kind)
                    } else {
                        open.insert(group.kind)
                    }
                }
                if group.isExpandable, open.contains(group.kind) {
                    AgentsEntries(
                        group: group,
                        place: place,
                        showsAll: showsAll.contains(group.kind),
                        onShowAll: { showsAll.insert(group.kind) }
                    )
                }
            }
        }
        .padding(AgentsLayout.disclosurePadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .systemCard()
        .clipShape(RoundedRectangle(cornerRadius: SightRadius.radiusLg, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(AgentsText.everythingElse)
        .frameProbe("others")
    }
}

/// A disclosure row (B6: `.row.can`, at least `size-row` high, `space-3` before and after and between its parts): a
/// chevron, the title in `body-strong`, the summary in `caption` and `ink-2` in the room left, and for macOS its tile.
/// It darkens to `surface-3` under the pointer while it can open. One element for VoiceOver: the title, then the
/// summary and whether it is open.
struct AgentsDisclosureRow: View {
    let group: AgentsGroup
    let place: Int
    let isOpen: Bool
    let toggle: () -> Void

    @State private var isHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: SightRadius.radiusMd, style: .continuous)
        let row = HStack(spacing: SightSpacing.space3) {
            chevron
            Text(verbatim: group.title)
                .sightType(.bodyStrong)
                .foregroundStyle(SightColor.ink)
                .lineLimit(1)
                .fixedSize()
                .frameProbe("others.\(place).title")
            Text(verbatim: group.summary)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink2)
                .agentsWrapped()
                .frame(maxWidth: .infinity, alignment: .leading)
                .frameProbe("others.\(place).summary")
            if group.kind == .system {
                AgentTile(kind: .system, size: .small)
                    .frameProbe("others.\(place).tile")
            }
        }
        .padding(.horizontal, SightSpacing.space3)
        .frame(maxWidth: .infinity, minHeight: SightSize.sizeRow)
        .background(isHovered && group.isExpandable ? SightColor.surface3 : .clear, in: shape)
        .contentShape(shape)
        .frameProbe("others.\(place)")
        if group.isExpandable {
            // The button is the element: one put in its place would be read and could not be pressed.
            Button(action: toggle) { row }
                .buttonStyle(.plain)
                .onHover { isHovered = $0 }
                .spoken(AgentsSpoken.disclosure(group, isOpen: isOpen))
        } else {
            row
                .accessibilityElement(children: .ignore)
                .spoken(AgentsSpoken.disclosure(group, isOpen: isOpen))
        }
    }

    /// The chevron (B6: `.g.chev.ink3`, 12 pt), right while the row is closed and down while it is open; a row that
    /// does not open keeps the space and draws nothing, so its title lines up with the others'.
    @ViewBuilder private var chevron: some View {
        if group.isExpandable {
            Image(systemName: isOpen ? "chevron.down" : "chevron.right")
                .font(.system(size: AgentsLayout.chevron, weight: .semibold))
                .foregroundStyle(SightColor.ink3)
                .frame(width: AgentsLayout.chevron)
                .accessibilityHidden(true)
                .frameProbe("others.\(place).chevron")
        } else {
            Color.clear.frame(width: AgentsLayout.chevron, height: AgentsLayout.chevron)
        }
    }
}

/// The rows an open disclosure row opens in place: its line above them (the browsers' line, `caption` and `ink-3`), one
/// line each with the neutral tile, the app's name, and what it did in `caption` and `ink-2` at the trailing edge, and
/// "Show all N" after the first `AgentsPage.rowsShown`. The entries past them are drawn lazily when asked for.
struct AgentsEntries: View {
    let group: AgentsGroup
    let place: Int
    let showsAll: Bool
    let onShowAll: () -> Void

    @Environment(\.agentsScrolls) private var scrolls
    @Environment(\.sightFormatter) private var formatter

    var body: some View {
        let shown = AgentsBounds.shown(counts: [group.entries.count], showsAll: showsAll)
        let entries = Array(group.entries.prefix(shown.counts.first ?? 0))
        VStack(alignment: .leading, spacing: 0) {
            if let note = group.note {
                Text(verbatim: note)
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink3)
                    .padding(.leading, AgentsLayout.entryIndent)
                    .padding(.trailing, SightSpacing.space3)
                    .padding(.vertical, SightSpacing.space1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frameProbe("others.\(place).note")
            }
            if scrolls {
                LazyVStack(alignment: .leading, spacing: 0) { rows(entries) }
            } else {
                VStack(alignment: .leading, spacing: 0) { rows(entries) }
            }
            if shown.hasMore {
                Button(action: onShowAll) {
                    Text(verbatim: AgentsText.showAll(formatter.count(group.entries.count)))
                }
                .buttonStyle(.sightQuiet)
                .padding(.leading, AgentsLayout.entryIndent - SightSpacing.space3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frameProbe("others.\(place).showAll")
            }
        }
    }

    private func rows(_ entries: [AgentsGroup.Entry]) -> some View {
        ForEach(Array(entries.enumerated()), id: \.element.id) { offset, entry in
            HStack(spacing: SightSpacing.space3) {
                AgentTile(kind: .neutral, size: .small)
                    .accessibilityHidden(true)
                Text(entry.name.drawn(.body))
                    .sightType(.body)
                    .foregroundStyle(SightColor.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frameProbe("others.\(place).entry.\(offset).name")
                Text(entry.detail.drawn(.caption))
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink2)
                    .lineLimit(1)
                    .fixedSize()
                    .frameProbe("others.\(place).entry.\(offset).detail")
            }
            .padding(.leading, AgentsLayout.entryIndent)
            .padding(.trailing, SightSpacing.space3)
            .frame(maxWidth: .infinity, minHeight: SightSize.sizeRowCompact)
            .frameProbe("others.\(place).entry.\(offset)")
            .help(Text(verbatim: AgentsSpoken.help(entry)))
            .accessibilityElement(children: .ignore)
            .spoken(AgentsSpoken.entry(entry))
        }
    }
}
