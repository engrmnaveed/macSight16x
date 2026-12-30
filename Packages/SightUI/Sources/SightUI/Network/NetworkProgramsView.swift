// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The card of a day of addresses alone (views.md §15.9), which no frame draws: a header on `surface-2`, a row for each
/// program under a hairline, one for what never left this Mac, and B9's line that says how many programs do not show,
/// in B9's System card.
///
/// It is built from parts the design has: B9's card, header, title styles and last line, the timeline's marks, and the
/// way the Agents list's Apps row opens (B6). It takes prebuilt rows, words nothing and reads no clock.
///
/// The card is one container for VoiceOver; each title is a header; each row is one element that says whether it is
/// open, and what an open row adds under it is an element a line. Nothing animates.
public struct NetworkProgramsView: View {
    private let programs: NetworkPrograms
    private let fold: NetworkFold?
    private let notListed: [String]
    private let showAll: (() -> Void)?

    @State private var open: Set<NetworkRow.Identity>
    @Environment(\.networkPageScrolls) private var scrolls

    /// Makes the card for the rows of a day, with what is said under them of what does not show, and what choosing
    /// "Show all" does: with nothing to do there is no button. `initiallyOpen` are the rows open to begin with.
    public init(
        _ programs: NetworkPrograms,
        fold: NetworkFold? = nil,
        notListed: [String] = [],
        initiallyOpen: Set<NetworkRow.Identity> = [],
        showAll: (() -> Void)? = nil
    ) {
        self.programs = programs
        self.fold = fold
        self.notListed = notListed
        self.showAll = showAll
        _open = State(initialValue: initiallyOpen)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NetworkProgramHeader()
            if scrolls {
                LazyVStack(alignment: .leading, spacing: 0) { rows }
            } else {
                rows
            }
            if let thisMac = programs.thisMac {
                NetworkThisMacRowView(row: thisMac, hasRuleAbove: !programs.rows.isEmpty)
            }
            if fold != nil || !notListed.isEmpty {
                NetworkFoldRow(fold: fold, notListed: notListed, showAll: showAll)
            }
        }
        .networkCard()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(NetworkText.programs)
    }

    private var rows: some View {
        ForEach(Array(programs.rows.enumerated()), id: \.element.id) { place, row in
            NetworkProgramRowView(row: row, place: place, isOpen: open.contains(row.id)) {
                if open.contains(row.id) {
                    open.remove(row.id)
                } else {
                    open.insert(row.id)
                }
            }
        }
    }
}

/// The header (B9: `.nr.h`): `size-row-compact` high on `surface-2`, the titles in `caption` and `ink-3`, each a header
/// for VoiceOver.
struct NetworkProgramHeader: View {
    var body: some View {
        NetworkProgramColumns {
            title(NetworkText.columnUsedBy, probe: "usedBy")
            title(NetworkText.columnAddress, probe: "address")
            title(NetworkText.columnLastSeen, probe: "lastSeen")
        }
        .background(SightColor.surface2)
        .frameProbe("header")
    }

    private func title(_ words: String, probe: String) -> some View {
        Text(verbatim: words)
            .sightType(.caption)
            .foregroundStyle(SightColor.ink3)
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: NetworkLayout.headerHeight, alignment: .leading)
            .spoken(NetworkSpoken.header(words))
            .accessibilityAddTraits(.isHeader)
            .frameProbe("header.\(probe)")
    }
}

/// One program's row: `size-row` high with one line, and as high as its lines need with more, each cell from the top.
///
/// A row with more places than it shows is a button, as the Agents list's Apps row is: a chevron, `surface-3` under the
/// pointer, and what it opens in place under it, so that nothing it already shows moves. A row that shows everything
/// keeps the chevron's space and is no button.
struct NetworkProgramRowView: View {
    let row: NetworkProgramRow
    let place: Int
    let isOpen: Bool
    let toggle: () -> Void

    @State private var isHovered = false

    var body: some View {
        let isOpen = isOpen && row.isExpandable
        let summary = summary(isOpen: isOpen)
        let spoken = NetworkSpoken.program(row, isOpen: isOpen)
        VStack(alignment: .leading, spacing: 0) {
            if row.isExpandable {
                // The button is the element: one put in its place would be read and could not be pressed.
                Button(action: toggle) { summary }
                    .buttonStyle(.plain)
                    .onHover { isHovered = $0 }
                    .spoken(spoken)
            } else {
                summary
                    .accessibilityElement(children: .ignore)
                    .spoken(spoken)
            }
            if isOpen {
                NetworkProgramLines(row: row, place: place)
            }
        }
        .overlay(alignment: .top) {
            if place > 0 {
                HairlineDivider()
                    .frameProbe("program.\(place).line")
            }
        }
        .frameProbe("program.\(place)")
    }

    private func summary(isOpen: Bool) -> some View {
        let chevron: NetworkProgramName.Chevron = isOpen ? .open : .closed
        return NetworkProgramColumns(
            paddingAbove: NetworkLayout.programPadding,
            paddingBelow: isOpen ? NetworkLayout.programLineGap : NetworkLayout.programPadding
        ) {
            NetworkProgramName(
                mark: ActivityActorMark(actor: row.actor), name: row.name.text, help: row.name.spoken,
                chevron: row.isExpandable ? chevron : .none, probe: "program.\(place)",
                hasAgentInside: row.hasAgentInside
            )
            NetworkProgramPlaces(row: row, place: place, isOpen: isOpen)
            NetworkProgramLastSeen(words: row.lastSeen, probe: "program.\(place)")
        }
        .background(isHovered && row.isExpandable ? SightColor.surface3 : .clear)
        .contentShape(Rectangle())
        .frameProbe("program.\(place).summary")
    }
}

/// The row of what never left this Mac: this Mac's symbol on the neutral tile, "This Mac only", and in the Address
/// column the programs that used it, on two lines at most.
struct NetworkThisMacRowView: View {
    let row: NetworkThisMacRow
    let hasRuleAbove: Bool

    var body: some View {
        NetworkProgramColumns(
            paddingAbove: NetworkLayout.programPadding, paddingBelow: NetworkLayout.programPadding
        ) {
            NetworkProgramName(
                mark: ActivityActorMark(actor: .other, symbol: NetworkGroup.Kind.thisMac.symbol),
                name: AttributedString(row.title), help: row.title, chevron: .none, probe: "thisMac"
            )
            Text(row.users.text)
                .sightType(.body)
                .foregroundStyle(SightColor.ink)
                .lineLimit(NetworkStyle.lines(.words))
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
                .helpTag(row.users.spoken)
                .frameProbe("thisMac.users")
                .frame(maxWidth: .infinity, minHeight: NetworkLayout.programLine, alignment: .leading)
            NetworkProgramLastSeen(words: row.lastSeen, probe: "thisMac")
        }
        .overlay(alignment: .top) {
            if hasRuleAbove {
                HairlineDivider()
                    .frameProbe("thisMac.line")
            }
        }
        .frameProbe("thisMac")
        .accessibilityElement(children: .ignore)
        .spoken(NetworkSpoken.thisMac(row))
    }
}
