// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The page of one agent's session, or one bot's day, at 1× (B7, and X3 with Increase Contrast; views.md §14.8): who it
/// is, one sentence, the timeline and the ledger of who it talked to. Where the page's figures are the least there may
/// have been, one line under the sentence says why, the line the Agents list has under its rows (`AgentsNoticeLine`).
/// Where the page stands as it was last read, a line of the same kind right under the header says so.
///
/// It takes a page made elsewhere and words nothing about the session. Everything on it is to read: the one control is
/// "Show all" under the ledger. Pause, the scope, the reach and the resources that B7 draws are later tickets', and
/// nothing stands in their place: the room beside the ledger is left empty for them. "Now" is never read here, nothing
/// animates, and nothing wires the page into the window yet.
public struct AgentSessionView: View {
    private let page: AgentSessionPage
    /// Whether the ledger starts with every row, for a preview or a test.
    private let showsAll: Bool

    @Environment(\.agentsScrolls) private var scrolls

    /// Makes the view of a page.
    public init(page: AgentSessionPage) {
        self.init(page: page, showsAll: false)
    }

    init(page: AgentSessionPage, showsAll: Bool) {
        self.page = page
        self.showsAll = showsAll
    }

    public var body: some View {
        // Where things go on the timeline depends on its width, which is the content area's less what is fixed.
        GeometryReader { room in
            if scrolls {
                ScrollView(.vertical) { content(width: room.size.width) }
                    .scrollBounceBehavior(.basedOnSize)
            } else {
                // As tall as it needs to be, as inside the scroll view: a page is never squeezed into a window.
                content(width: room.size.width)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func content(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: SessionLayout.pageGap) {
            SessionHeaderView(header: page.header)
            if let notReadAgain = page.notReadAgain {
                AgentsNoticeLine(text: notReadAgain, inset: 0, probe: "notReadAgain")
            }
            if let summary = page.summary {
                Text(summary.text)
                    .sightType(.heading)
                    .foregroundStyle(SightColor.ink)
                    .agentsWrapped()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frameProbe("summary")
                    .accessibilityLabel(summary.spoken)
            }
            if let notice = page.notice {
                AgentsNoticeLine(text: notice, inset: 0)
            }
            if let timeline = page.timeline {
                SessionTimelineView(timeline: timeline, laneWidth: SessionLayout.laneWidth(content: width))
            }
            if let ledger = page.ledger {
                SessionLedgerView(ledger: ledger, showsAll: showsAll)
                    .id(page.id)
                    .frame(width: SessionLayout.ledgerWidth(content: width))
            }
        }
        .padding(WindowLayout.contentInsets)
        .frame(width: width, alignment: .topLeading)
    }
}

/// The header of a session's page (B7): the 48 pt tile, the name in `title` with its chip, and under them the project
/// in `body-strong` and `ink` beside the state in `body` and `ink-2`. A name is never cut: it wraps, and the header
/// grows. One heading for VoiceOver.
struct SessionHeaderView: View {
    let header: AgentSessionHeader

    var body: some View {
        HStack(spacing: SessionLayout.headerGap) {
            AgentTile(kind: header.kind == .agent ? .agent : .bot, size: .header, under: SightColor.surface0)
                .frameProbe("header.tile")
            VStack(alignment: .leading, spacing: SessionLayout.headerLineGap) {
                HStack(spacing: SessionLayout.chipGap) {
                    Text(Self.title(header.name))
                        .sightType(.title)
                        .foregroundStyle(SightColor.ink)
                        .agentsWrapped()
                        .frameProbe("header.name")
                    SessionKindChip(kind: header.kind)
                        .frameProbe("header.chip")
                }
                Text(Self.line(header))
                    .sightType(.body)
                    .foregroundStyle(SightColor.ink2)
                    .agentsWrapped()
                    .frameProbe("header.line")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frameProbe("header")
        .accessibilityElement(children: .ignore)
        .spoken(SessionSpoken.header(header))
        .accessibilityAddTraits(.isHeader)
    }

    /// The name in `title`: the whole of it is the name, so the title's own weight is the name's.
    nonisolated static func title(_ name: AgentWords) -> AttributedString {
        var title = name.drawn(.body)
        title.font = TypeStyle.title.font
        return title
    }

    /// The line under the name: the project in `ink`, then the state. Without a project it is the state alone.
    nonisolated static func line(_ header: AgentSessionHeader) -> AttributedString {
        guard let project = header.project else { return header.state.drawn(.body) }
        var line = project.drawn(.body)
        line.foregroundColor = SightColor.ink
        line.append(AttributedString(SessionText.separator))
        line.append(header.state.drawn(.body))
        return line
    }
}

/// What a page is about, beside its name (B7: `.chip.agent`): 20 high with `radius-sm` corners and `space-2` at the
/// sides, the kind's badge in `accent` and its word in `caption` and `ink` on `accent-soft`. With Increase Contrast it
/// gains a `line` outline (X3: `.sight.ic .chip`).
struct SessionKindChip: View {
    let kind: AgentSessionHeader.Kind

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.sightIncreasedContrast) private var contrastOverride

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: SightRadius.radiusSm, style: .continuous)
        HStack(spacing: SightSpacing.space1) {
            Image(systemName: Self.symbol(kind))
                .font(.system(size: AgentsLayout.smallGlyph, weight: .semibold))
                .foregroundStyle(SightColor.accent)
                .accessibilityHidden(true)
            Text(verbatim: SessionSpoken.chip(kind))
                .sightType(.caption)
                .foregroundStyle(SightColor.ink)
        }
        .padding(.horizontal, SightSpacing.space2)
        .frame(height: AgentsLayout.chipHeight)
        .background { shape.fill(SightColor.accentSoft) }
        .overlay {
            if increasedContrast(contrastOverride, system: contrast) {
                shape.strokeBorder(SightColor.line, lineWidth: HairlineDivider.width)
            }
        }
        .fixedSize()
    }

    /// The kind's badge, the one its tile has.
    static func symbol(_ kind: AgentSessionHeader.Kind) -> String {
        switch kind {
        case .agent: ActivityActorMark.Symbol.agentBadge
        case .bot: ActivityActorMark.Symbol.botBadge
        }
    }
}
