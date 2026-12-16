// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// B9's card at 1× (views.md §15): a header on `surface-2`, then a row for each destination in groups, under a
/// hairline where a group starts, in one System card (`surface-1`, a `line` outline, `radius-lg`), which clips what is
/// inside it. Nothing opens and nothing folds: no chevron at 1× (the lead's ruling Q8), no "N more services" line, and
/// no summary sentence, which later pieces add.
///
/// It takes a prebuilt ledger, words nothing and reads no clock. Where the width it is given has room for every column
/// the card draws them all; in a narrower window First seen leaves (`NetworkLayout.showsFirstSeen`), in the header and
/// every row alike, and the Service column keeps its floor. One width decides and lays out, as Activity's table does.
///
/// The card is one container for VoiceOver, named "Destinations by service" (B9's `aria-label`); each title is a
/// header; each row is one element that reads its cells in column order (`NetworkSpoken`). Nothing animates.
public struct NetworkLedgerView: View {
    private let ledger: NetworkLedger

    /// Makes the card for a ledger.
    public init(_ ledger: NetworkLedger) {
        self.ledger = ledger
    }

    public var body: some View {
        let widest = NetworkLayout.firstSeenRowWidth
        ViewThatFits(in: .horizontal) {
            card(showsFirstSeen: true)
                .frame(minWidth: widest, idealWidth: widest, maxWidth: .infinity, alignment: .topLeading)
            card(showsFirstSeen: false)
        }
    }

    private func card(showsFirstSeen: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: SightRadius.radiusLg, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            NetworkHeaderView(showsFirstSeen: showsFirstSeen)
            ForEach(ledger.entries) { entry in
                NetworkRowView(entry: entry, showsFirstSeen: showsFirstSeen)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .systemCard()
        .clipShape(shape)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(NetworkText.ledger)
        .frameProbe("card")
    }
}

/// The header (B9: `.nr.h`): `size-row-compact` high on `surface-2`, the titles in `caption` and `ink-3`, Data today at
/// its column's trailing edge. Every title is a header for VoiceOver. The chevron's column has no title.
struct NetworkHeaderView: View {
    let showsFirstSeen: Bool

    var body: some View {
        NetworkColumns(minHeight: NetworkLayout.headerHeight, showsFirstSeen: showsFirstSeen) {
            title(NetworkText.columnCategory, probe: "category")
            title(NetworkText.columnService, probe: "service")
            title(NetworkText.columnUsedBy, probe: "usedBy")
            title(NetworkText.columnData, probe: "data", alignment: .trailing)
            if showsFirstSeen {
                title(NetworkText.columnFirstSeen, probe: "firstSeen")
            }
            title(NetworkText.columnStatus, probe: "status")
        }
        .background(SightColor.surface2)
        .frameProbe("header")
    }

    private func title(_ words: String, probe: String, alignment: Alignment = .leading) -> some View {
        Text(verbatim: words)
            .sightType(.caption)
            .foregroundStyle(SightColor.ink3)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: alignment)
            .spoken(NetworkSpoken.header(words))
            .accessibilityAddTraits(.isHeader)
            .frameProbe("header.\(probe)")
    }
}

/// One destination's row (B9: `.nr`): at least `size-row` high, `size-row-2` for a place shown by its host or address,
/// with the card's own padding at each side, its cells in their columns, a hairline above it where its group starts.
/// The group's symbol and name stand on its first row only.
///
/// One element for VoiceOver (`NetworkSpoken.row`), which reads the group on every row. The cells that can be cut
/// carry their whole plain reading as a help tag.
struct NetworkRowView: View {
    let entry: NetworkLedger.Entry
    let showsFirstSeen: Bool

    var body: some View {
        let row = entry.row
        let place = entry.place
        let help = NetworkSpoken.help(row)
        NetworkColumns(minHeight: NetworkLayout.rowHeight(row.form), showsFirstSeen: showsFirstSeen) {
            if entry.startsGroup {
                NetworkCategoryCell(group: row.group, place: place)
            } else {
                Color.clear.frame(height: 0)
            }
            NetworkServiceCell(row: row, help: help, place: place)
            NetworkUsersCell(users: row.users, place: place)
                .helpTag(help.users)
            NetworkAmountCell(amount: row.data, place: place)
            if showsFirstSeen {
                NetworkFirstSeenCell(words: row.firstSeen, place: place)
            }
            NetworkStatusCell(status: row.status, text: row.statusText, place: place)
                .helpTag(help.status)
        }
        .overlay(alignment: .top) {
            if entry.hasRuleAbove {
                HairlineDivider()
                    .frameProbe("row.\(place).line")
            }
        }
        .frameProbe("row.\(place)")
        .accessibilityElement(children: .ignore)
        .spoken(NetworkSpoken.row(row))
    }
}
