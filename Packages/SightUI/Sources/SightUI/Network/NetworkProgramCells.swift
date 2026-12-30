// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The Used by cell of a list by program: the chevron or its space (B6: `.g.chev.ink3`, 12 pt), the mark, and the name
/// in `body` and `ink` on two lines at most, with its whole plain reading as a help tag. An app with an agent inside
/// has that mark beside its name, or under it where the column has no room for both.
struct NetworkProgramName: View {
    /// What stands in the chevron's space.
    enum Chevron {
        case none
        case closed
        case open
    }

    let mark: ActivityActorMark
    let name: AttributedString
    let help: String
    let chevron: Chevron
    let probe: String
    var hasAgentInside = false

    var body: some View {
        HStack(alignment: .top, spacing: NetworkLayout.programGap) {
            chevronSpace
                .frame(width: AgentsLayout.chevron, height: NetworkLayout.programLine)
            mark
                .frameProbe("\(probe).mark")
            Group {
                if hasAgentInside {
                    ConnectionFlowLayout(gap: NetworkLayout.programGap) {
                        nameText
                        AgentInsideChip()
                            .frameProbe("\(probe).chip")
                    }
                } else {
                    nameText
                }
            }
            .frame(maxWidth: .infinity, minHeight: NetworkLayout.programLine, alignment: .leading)
        }
    }

    private var nameText: some View {
        Text(name)
            .sightType(.body)
            .foregroundStyle(SightColor.ink)
            .lineLimit(NetworkStyle.lines(.words))
            .multilineTextAlignment(.leading)
            .truncationMode(.tail)
            .fixedSize(horizontal: false, vertical: true)
            .helpTag(help)
            .frameProbe("\(probe).name")
    }

    @ViewBuilder private var chevronSpace: some View {
        if chevron == .none {
            Color.clear
        } else {
            Image(systemName: chevron == .open ? "chevron.down" : "chevron.right")
                .font(.system(size: AgentsLayout.chevron, weight: .semibold))
                .foregroundStyle(SightColor.ink3)
                .accessibilityHidden(true)
                .frameProbe("\(probe).chevron")
        }
    }
}

/// The Address cell of a program: the count in `body` and `ink` over the newest addresses, or a lone address in the
/// count's place; how many more there are while the row is closed; and what is said of the places that are not kept.
struct NetworkProgramPlaces: View {
    let row: NetworkProgramRow
    let place: Int
    let isOpen: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: NetworkLayout.programLineGap) {
            if let title = row.title {
                Text(verbatim: title)
                    .sightType(.body)
                    .foregroundStyle(SightColor.ink)
                    .frameProbe("program.\(place).title")
                    .frame(minHeight: NetworkLayout.programLine, alignment: .leading)
            }
            ForEach(0 ..< row.linesWhenClosed, id: \.self) { line in
                let isFirst = row.title == nil && line == 0
                NetworkProgramLine(line: row.lines[line], ink: isFirst ? SightColor.ink : SightColor.ink2)
                    .frameProbe("program.\(place).address.\(line)")
                    .frame(minHeight: isFirst ? NetworkLayout.programLine : nil, alignment: .leading)
            }
            if !isOpen {
                if let more = row.moreWhenClosed {
                    NetworkProgramWords(words: more, ink: SightColor.ink3)
                        .frameProbe("program.\(place).more")
                }
                NetworkProgramNotes(row: row, place: place)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// What an open row adds under it: the rest of its places, a line each, then how many it does not list and what is said
/// of those that are not kept. The lines are drawn as they come into sight.
struct NetworkProgramLines: View {
    let row: NetworkProgramRow
    let place: Int

    @Environment(\.networkPageScrolls) private var scrolls

    var body: some View {
        NetworkProgramColumns(paddingBelow: NetworkLayout.programPadding) {
            Color.clear.frame(height: 0)
            VStack(alignment: .leading, spacing: NetworkLayout.programLineGap) {
                if scrolls {
                    LazyVStack(alignment: .leading, spacing: NetworkLayout.programLineGap) { lines }
                } else {
                    lines
                }
                if let more = row.moreWhenOpened {
                    NetworkProgramWords(words: more, ink: SightColor.ink3)
                        .frameProbe("program.\(place).more")
                }
                NetworkProgramNotes(row: row, place: place)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frameProbe("program.\(place).opened")
    }

    private var lines: some View {
        ForEach(row.linesWhenClosed ..< row.lines.count, id: \.self) { line in
            NetworkProgramLine(line: row.lines[line], ink: SightColor.ink2)
                .accessibilityElement(children: .ignore)
                .spoken(SpokenElement(label: NetworkSpoken.place(row.lines[line])))
                .frameProbe("program.\(place).address.\(line)")
        }
    }
}

/// One place of a program, in the type B9 has for it. A host and an address wrap and are never cut.
///
/// What an address says of itself stands beside it in `caption` where both have room on one line, and under it where
/// they have not, which only a long IPv6 address at a narrow window's width comes to.
struct NetworkProgramLine: View {
    let line: NetworkProgramRow.Line
    let ink: Color

    var body: some View {
        if let network = line.network {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: NetworkLayout.programGap) {
                    place
                    NetworkProgramWords(words: network, ink: SightColor.ink3)
                }
                VStack(alignment: .leading, spacing: NetworkLayout.programLineGap) {
                    place
                    NetworkProgramWords(words: network, ink: SightColor.ink3)
                }
            }
        } else {
            place
        }
    }

    private var place: some View {
        let title = NetworkStyle.title(line.content)
        return Text(line.text.text)
            .sightType(title.type, lineHeight: title.lineHeight)
            .foregroundStyle(ink)
            .lineLimit(NetworkStyle.lines(line.content))
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// What is said of a program's places that are not kept, a line each.
struct NetworkProgramNotes: View {
    let row: NetworkProgramRow
    let place: Int

    var body: some View {
        ForEach(row.notes.indices, id: \.self) { note in
            NetworkProgramWords(words: row.notes[note], ink: SightColor.ink2)
                .frameProbe("program.\(place).note.\(note)")
        }
    }
}

/// A line of Sight's own words in the Address column, in `caption`.
struct NetworkProgramWords: View {
    let words: String
    let ink: Color

    var body: some View {
        Text(verbatim: words)
            .sightType(.caption)
            .foregroundStyle(ink)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The Last seen cell, in the type of B9's First seen: `caption` and `ink-2`.
struct NetworkProgramLastSeen: View {
    let words: String
    let probe: String

    var body: some View {
        Text(verbatim: words)
            .sightType(.caption)
            .foregroundStyle(SightColor.ink2)
            .fixedSize(horizontal: false, vertical: true)
            .frameProbe("\(probe).lastSeen")
            .frame(maxWidth: .infinity, minHeight: NetworkLayout.programLine, alignment: .leading)
    }
}
