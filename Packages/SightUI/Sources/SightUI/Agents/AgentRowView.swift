// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// A row as one surface (B6: a grid row of `size-row-2`, 44 pt, at the least; F3's compact row `size-row-compact`):
/// the row's words read as one element for VoiceOver, a button when the window can open the row, and the row's own
/// cells drawn over it. The cells are hidden from VoiceOver, since the element reads them; where the row opens they
/// take no click, so a click on any of them opens it and only a control inside the row (Pause, "Tell Sight what this
/// is") answers for itself.
struct AgentsRowSurface<Content: View>: View {
    let spoken: SpokenElement
    let open: (@MainActor () -> Void)?
    var minHeight: CGFloat = SightSize.sizeRow2
    /// The help tag over the row: the names it shows, whole (`AgentsSpoken.help`), since a name is cut at its end. It
    /// stands on the surface behind the cells, which take no hit where the row opens, so it never changes a click.
    var help: String?
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity, minHeight: minHeight)
            .background {
                if let help {
                    element.help(Text(verbatim: help))
                } else {
                    element
                }
            }
    }

    @ViewBuilder private var element: some View {
        if let open {
            Button(action: open) {
                Color.clear.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .spoken(spoken)
        } else {
            Color.clear
                .accessibilityElement(children: .ignore)
                .spoken(spoken)
        }
    }
}

extension View {
    /// A cell of a row: read by the row's element, never by itself, and, where the row opens, a part of what a click
    /// opens.
    func agentsCell(opens: Bool) -> some View {
        accessibilityHidden(true).allowsHitTesting(!opens)
    }

    /// Words that are figures wrap onto a second line where they do not fit, and are never cut: a number must not
    /// lose its unit (views.md §2, "A number is never cut"; the lead's ruling G6). A name is cut at its end instead.
    func agentsWrapped() -> some View {
        lineLimit(nil).fixedSize(horizontal: false, vertical: true)
    }
}

/// An agent's or a bot's row (B6): the tile, the name over its state, the project over its totals, the exposure,
/// and, where the page gives them and the card has room, the scope, the sparkline and Pause. The columns are the
/// card's (`AgentsLayout.columns(width:_:)`), so every row of a card lines up; a row with no value for a column draws
/// nothing in it. Names are drawn from their places in each cell, never found in the text. Only the exposure line
/// carries a color, a warning triangle in `warn` with its words in `ink`.
///
/// The state, the middle cell's lines under the project and the scope's second line are figures and words: they wrap
/// where they do not fit, so the row is as tall as its tallest cell and its padding, and at least 44. A name and a
/// project are cut at their end.
struct AgentRowView: View {
    let row: AgentRow
    let place: Int
    let variant: AgentsLayout.Variant
    let actions: AgentsActions

    var body: some View {
        let commands = AgentsRowCommands(row: row, actions: actions)
        let opens = commands.open != nil
        AgentsRowSurface(
            spoken: AgentsSpoken.row(row, showsScope: variant.hasScope),
            open: commands.open,
            help: AgentsSpoken.help(row)
        ) {
            AgentsColumnsLayout(variant: variant) {
                AgentTile(kind: row.kind.tile, size: .row)
                    .frameProbe("row.\(place).tile")
                    .agentsCell(opens: opens)
                title.agentsCell(opens: opens)
                middle.agentsCell(opens: opens)
                if variant.hasScope {
                    scope.agentsCell(opens: opens)
                }
                if variant.hasSparkline {
                    sparkline.agentsCell(opens: opens)
                }
                if variant.hasPause {
                    pause(commands)
                }
            }
            .padding(.horizontal, AgentsLayout.rowPadding)
            .padding(.vertical, AgentsLayout.rowVertical)
        }
        .frameProbe("row.\(place)")
    }

    /// The name over its state (B6: `.t-strong` over `.t-caption.ink2`): the name on one line cut at its end, the state
    /// wrapped.
    private var title: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(row.name.drawn(.body))
                .sightType(.bodyStrong)
                .foregroundStyle(SightColor.ink)
                .lineLimit(1)
                .truncationMode(.tail)
                .frameProbe("row.\(place).name")
            if let state = row.state {
                Text(state.drawn(.caption))
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink2)
                    .agentsWrapped()
                    .frameProbe("row.\(place).state")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frameProbe("row.\(place).title")
    }

    /// The project over the totals, the totals alone when there is no project, why they count no places, and the
    /// exposure last.
    private var middle: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(row.middle.enumerated()), id: \.offset) { line, entry in
                switch entry {
                case let .project(words):
                    Text(words.drawn(.body))
                        .sightType(.body)
                        .foregroundStyle(SightColor.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frameProbe("row.\(place).middle.\(line)")
                case let .totals(words, isFirst):
                    Text(words.drawn(isFirst ? .body : .caption))
                        .sightType(isFirst ? .body : .caption)
                        .foregroundStyle(isFirst ? SightColor.ink : SightColor.ink2)
                        .agentsWrapped()
                        .frameProbe("row.\(place).middle.\(line)")
                case let .unkept(words):
                    Text(words.drawn(.caption))
                        .sightType(.caption)
                        .foregroundStyle(SightColor.ink2)
                        .agentsWrapped()
                        .frameProbe("row.\(place).middle.\(line)")
                case let .exposure(words):
                    AgentExposureLine(words: words)
                        .frameProbe("row.\(place).middle.\(line)")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frameProbe("row.\(place).middle")
    }

    /// The scope's name over its second line, or nothing for a row with no scope in a card that has some.
    @ViewBuilder private var scope: some View {
        if let scope = row.scope {
            VStack(alignment: .leading, spacing: 0) {
                Text(scope.name.drawn(.body))
                    .sightType(.body)
                    .foregroundStyle(SightColor.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frameProbe("row.\(place).scope.name")
                Text(scope.line.drawn(.caption))
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink2)
                    .agentsWrapped()
                    .frameProbe("row.\(place).scope.line")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frameProbe("row.\(place).scope")
        } else {
            Color.clear.frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder private var sparkline: some View {
        if let trend = row.trend {
            AgentsSparkline(trend: trend)
                .frame(maxWidth: .infinity)
                .frameProbe("row.\(place).sparkline")
        } else {
            Color.clear.frame(maxWidth: .infinity)
        }
    }

    /// "Pause", at the column's trailing edge (B6: `justify-self: end`), a control of its own for VoiceOver that names
    /// its row (the lead's ruling G8).
    @ViewBuilder private func pause(_ commands: AgentsRowCommands) -> some View {
        if let pause = commands.pause {
            Button(action: pause) {
                Text(verbatim: AgentsText.pause)
            }
            .buttonStyle(.sightPlain)
            .spoken(AgentsSpoken.pause(row))
            .fixedSize()
            .frameProbe("row.\(place).pause")
            .frame(maxWidth: .infinity, alignment: .trailing)
        } else {
            Color.clear.frame(maxWidth: .infinity)
        }
    }
}

/// The exposure line (B6): a warning triangle in `warn` and, after it, the words in `caption` and `ink`, so that the
/// color is never alone: the triangle is a shape, and the words say what it means. The words wrap where they do not
/// fit, as the totals do.
struct AgentExposureLine: View {
    let words: AgentWords

    var body: some View {
        HStack(spacing: SightSpacing.space1) {
            Image(systemName: "triangle.fill")
                .font(.system(size: AgentsLayout.smallGlyph))
                .foregroundStyle(SightColor.warn)
                .accessibilityHidden(true)
                .frameProbe("exposure.glyph")
            Text(words.drawn(.caption))
                .sightType(.caption)
                .foregroundStyle(SightColor.ink)
                .agentsWrapped()
        }
    }
}

/// A possible agent's row (B6: `28px minmax(0, 1fr) auto`): a neutral tile, the program's name beside a notice chip
/// with its glyph and its word, what Sight saw under them, and "Tell Sight what this is" where the window can answer.
/// It is never an agent's row: no accent, no state, no totals, no scope and no Pause, and it does not open a session.
struct AgentPossibleRowView: View {
    let row: AgentRow
    let place: Int
    let actions: AgentsActions

    var body: some View {
        let commands = AgentsRowCommands(row: row, actions: actions)
        AgentsRowSurface(
            spoken: AgentsSpoken.possibleAgent(row),
            open: commands.open,
            help: AgentsSpoken.help(row)
        ) {
            HStack(spacing: AgentsLayout.columnGap) {
                AgentTile(kind: .neutral, size: .row)
                    .frameProbe("row.\(place).tile")
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: AgentsLayout.nameChipGap) {
                        Text(row.name.drawn(.body))
                            .sightType(.bodyStrong)
                            .foregroundStyle(SightColor.ink)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frameProbe("row.\(place).name")
                        AgentsNoticeChip(text: AgentsText.possibleAgent)
                            .frameProbe("row.\(place).chip")
                    }
                    if let state = row.state {
                        Text(state.drawn(.caption))
                            .sightType(.caption)
                            .foregroundStyle(SightColor.ink2)
                            .agentsWrapped()
                            .frameProbe("row.\(place).state")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(true)
                if let classify = commands.classify {
                    Button(action: classify) {
                        Text(verbatim: AgentsText.classify)
                    }
                    .buttonStyle(.sightPlain)
                    .spoken(AgentsSpoken.classify(row))
                    .fixedSize()
                    .frameProbe("row.\(place).classify")
                }
            }
            .padding(.horizontal, AgentsLayout.rowPadding)
            .padding(.vertical, AgentsLayout.rowVertical)
        }
        .frameProbe("row.\(place)")
    }
}
