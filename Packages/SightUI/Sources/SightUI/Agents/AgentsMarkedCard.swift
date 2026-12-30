// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// The card of the apps with an agent inside (views.md §14.4; no frame draws it): the group's label as the card of
/// agents and bots has them, and a row for each app under a hairline. It has no chevron, since it is always in sight.
///
/// It draws `AgentsPage.rowsShown` apps at most before "Show all", as the Apps row does, and the rest lazily.
struct AgentsMarkedCard: View {
    let group: AgentsMarkedApps
    @State private var showsAll = false

    @Environment(\.agentsScrolls) private var scrolls
    @Environment(\.sightFormatter) private var formatter

    var body: some View {
        let shown = AgentsBounds.shown(counts: [group.apps.count], showsAll: showsAll)
        let apps = Array(group.apps.prefix(shown.counts.first ?? 0))
        VStack(alignment: .leading, spacing: 0) {
            AgentsGroupLabel(text: AgentsText.appsWithAgent, hasLine: false, place: 2)
            if let note = group.note {
                Text(verbatim: note)
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink3)
                    .agentsWrapped()
                    .padding(.horizontal, AgentsLayout.rowPadding)
                    .padding(.bottom, SightSpacing.space2)
                    .frameProbe("marked.note")
            }
            if scrolls {
                LazyVStack(alignment: .leading, spacing: 0) { rows(apps) }
            } else {
                VStack(alignment: .leading, spacing: 0) { rows(apps) }
            }
            if shown.hasMore {
                Button {
                    showsAll = true
                } label: {
                    Text(verbatim: AgentsText.showAll(formatter.count(group.apps.count)))
                }
                .buttonStyle(.sightQuiet)
                .frameProbe("marked.showAll")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .systemCard()
        .clipShape(RoundedRectangle(cornerRadius: SightRadius.radiusLg, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(AgentsText.appsWithAgent)
        .frameProbe("marked")
    }

    private func rows(_ apps: [AgentsMarkedApps.App]) -> some View {
        ForEach(Array(apps.enumerated()), id: \.element.id) { place, app in
            HairlineDivider()
            AgentsMarkedRow(app: app, place: place)
        }
    }
}

/// An app with an agent inside: an app's neutral tile, its name with the mark beside it, under them which agents run in
/// it, and what it did today at the trailing edge. At least `size-row-2` high. A long name is cut at its end, with the
/// whole in its help tag; the sentences wrap, and what it did wraps where the row is too narrow for both. One element
/// for VoiceOver.
struct AgentsMarkedRow: View {
    let app: AgentsMarkedApps.App
    let place: Int

    var body: some View {
        HStack(spacing: AgentsLayout.columnGap) {
            AgentTile(kind: .neutral, size: .row)
                .frameProbe("marked.\(place).tile")
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: AgentsLayout.nameChipGap) {
                    Text(app.name.drawn(.body))
                        .sightType(.bodyStrong)
                        .foregroundStyle(SightColor.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(Text(verbatim: app.name.spoken))
                        .frameProbe("marked.\(place).name")
                    AgentInsideChip()
                        .frameProbe("marked.\(place).chip")
                }
                Text(app.inside.drawn(.caption))
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink2)
                    .agentsWrapped()
                    .frameProbe("marked.\(place).inside")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(app.detail.drawn(.caption))
                .sightType(.caption)
                .foregroundStyle(SightColor.ink2)
                .multilineTextAlignment(.trailing)
                .agentsWrapped()
                .frame(maxWidth: AgentsLayout.titleWidth, alignment: .trailing)
                .frameProbe("marked.\(place).detail")
        }
        .padding(.horizontal, AgentsLayout.rowPadding)
        .padding(.vertical, AgentsLayout.rowVertical)
        .frame(maxWidth: .infinity, minHeight: SightSize.sizeRow2)
        .accessibilityElement(children: .ignore)
        .spoken(AgentsSpoken.markedApp(app))
        .frameProbe("marked.\(place)")
    }
}
