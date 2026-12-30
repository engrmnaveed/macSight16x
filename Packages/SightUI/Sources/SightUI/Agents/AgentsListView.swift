// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

extension EnvironmentValues {
    /// Whether the Agents list scrolls when it is taller than its room. Previews and frame checks set `false` to draw
    /// everything at once, since a `ScrollView` does not render into an image (views.md §5.1).
    @Entry var agentsScrolls = true
}

/// B6: the status line in `heading`, the card of agents and bots, the card of the apps with an agent inside, the card
/// of Apps and macOS, and the closing line (views.md §14.4), at every depth alike (ruling Q18). The Offline banner
/// stands above them (F3).
///
/// It takes a page made elsewhere and words nothing. The card is drawn at the widest of three variants that its width
/// holds: with every optional column the page gives (the scope, the sparkline, Pause), without the sparkline, then
/// without the scope as well, so no number is cut at the smallest window; Pause is the last column to go.
struct AgentsListView: View {
    let list: AgentsList
    let actions: AgentsActions
    /// Which of Apps and macOS are open when the view is first drawn, for a preview or a test; the person opens and
    /// closes them from there.
    var initiallyOpen: Set<AgentsGroup.Kind> = []

    @Environment(\.agentsScrolls) private var scrolls

    @Environment(\.sightFormatter) private var formatter

    var body: some View {
        let bounded = list.bounded()
        let page = VStack(alignment: .leading, spacing: AgentsLayout.pageGap) {
            if list.isOffline {
                AgentsBanner(text: SystemText.offline)
                    .frameProbe("offline")
            }
            Text(verbatim: list.status)
                .sightType(.heading)
                .foregroundStyle(SightColor.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
                .frameProbe("status")
            if !list.rows.isEmpty {
                fitted(bounded)
            }
            if bounded.hidden > 0 {
                let fallback = AgentsText.moreRows(formatter.count(bounded.hidden), isOne: bounded.hidden == 1)
                Text(verbatim: list.rest ?? fallback)
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink2)
                    .frameProbe("rest")
                    .padding(.horizontal, SightSpacing.space1)
            }
            if let marked = list.marked {
                AgentsMarkedCard(group: marked)
            }
            if !list.others.isEmpty {
                AgentsOthersCard(groups: list.others, initiallyOpen: initiallyOpen)
            }
            if let notice = list.notice {
                AgentsNoticeLine(text: notice)
            }
            if let footnote = list.footnote {
                Text(verbatim: footnote)
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink3)
                    .frameProbe("footnote")
                    .padding(.horizontal, SightSpacing.space1)
            }
        }
        .padding(WindowLayout.contentInsets)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        if scrolls {
            ScrollView(.vertical) { page }
                .scrollBounceBehavior(.basedOnSize)
        } else {
            // As high as it is, as in a scroll view: a page taller than its room is cut there, and squeezes no row.
            page.fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The card at the widest variant its width holds (`ViewThatFits`, as the 4× table chooses its columns).
    private func fitted(_ bounded: AgentsList.Bounded) -> some View {
        let rows = bounded.agents + bounded.possibleAgents + bounded.bots
        let variants = AgentsLayout.variants(
            hasScope: rows.contains { $0.scope != nil },
            hasSparkline: rows.contains { $0.trend != nil },
            hasPause: actions.pause != nil && (!bounded.agents.isEmpty || !bounded.bots.isEmpty)
        )
        return ViewThatFits(in: .horizontal) {
            card(variants[0], bounded)
                .frame(
                    minWidth: AgentsLayout.minimumCardWidth(variants[0]),
                    idealWidth: AgentsLayout.minimumCardWidth(variants[0]),
                    maxWidth: .infinity,
                    alignment: .topLeading
                )
            card(variants[1], bounded)
                .frame(
                    minWidth: AgentsLayout.minimumCardWidth(variants[1]),
                    idealWidth: AgentsLayout.minimumCardWidth(variants[1]),
                    maxWidth: .infinity,
                    alignment: .topLeading
                )
            card(variants[2], bounded)
        }
    }

    /// The card of agents and bots in a variant: the Agents group with its possible agents last, then the Bots group.
    /// A group none of whose rows is drawn has no label, so the card never shows an empty group over a rest line.
    private func card(_ variant: AgentsLayout.Variant, _ bounded: AgentsList.Bounded) -> some View {
        let agents = bounded.agents.count
        let possible = bounded.possibleAgents.count
        return VStack(alignment: .leading, spacing: 0) {
            if agents + possible > 0 {
                AgentsGroupLabel(text: AgentsText.agents, hasLine: false, place: 0)
                ForEach(Array(bounded.agents.enumerated()), id: \.element.id) { offset, row in
                    HairlineDivider().frameProbe("row.\(offset).line")
                    AgentRowView(row: row, place: offset, variant: variant, actions: actions)
                }
                ForEach(Array(bounded.possibleAgents.enumerated()), id: \.element.id) { offset, row in
                    HairlineDivider().frameProbe("row.\(agents + offset).line")
                    AgentPossibleRowView(row: row, place: agents + offset, actions: actions)
                }
            }
            if !bounded.bots.isEmpty {
                AgentsGroupLabel(text: AgentsText.bots, hasLine: agents + possible > 0, place: 1)
                ForEach(Array(bounded.bots.enumerated()), id: \.element.id) { offset, row in
                    HairlineDivider().frameProbe("row.\(agents + possible + offset).line")
                    AgentRowView(row: row, place: agents + possible + offset, variant: variant, actions: actions)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .systemCard()
        .clipShape(RoundedRectangle(cornerRadius: SightRadius.radiusLg, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(AgentsText.list)
        .frameProbe("card")
    }
}

/// A group's label over its rows (B6: `h2.lbl`, `padding: 12px 16px 8px`), in `caption` and `ink-3`; the frame's is
/// 11/14 semibold, which no type token is (views.md §13.8, the precedent). The second group has a hairline above it.
/// A heading for VoiceOver.
struct AgentsGroupLabel: View {
    let text: String
    let hasLine: Bool
    let place: Int

    var body: some View {
        VStack(spacing: 0) {
            if hasLine {
                HairlineDivider().frameProbe("label.\(place).line")
            }
            Text(verbatim: text)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink3)
                .padding(AgentsLayout.labelPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frameProbe("label.\(place)")
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityAddTraits(.isHeader)
    }
}
