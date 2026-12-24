// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// B9's card at 1× (views.md §15): a header on `surface-2`, then a row for each destination in groups, under a
/// hairline where a group starts, and under the last a line that says how many places do not show, in one System card
/// (`surface-1`, a `line` outline, `radius-lg`), which clips what is inside it. No row opens: there is no chevron at 1×
/// (the lead's ruling Q8).
///
/// It takes a prebuilt ledger, words nothing and reads no clock. Where the width it is given has room for every column
/// the card draws them all; in a narrower window First seen leaves (`NetworkLayout.showsFirstSeen`), in the header and
/// every row alike, and the Service column keeps its floor. One width decides and lays out, as Activity's table does.
///
/// The card is one container for VoiceOver, named "Destinations by service" (B9's `aria-label`); each title is a
/// header; each row is one element that reads its cells in column order (`NetworkSpoken`). Nothing animates.
public struct NetworkLedgerView: View {
    private let ledger: NetworkLedger
    private let fold: NetworkFold?
    private let notListed: [String]
    private let showAll: (() -> Void)?

    @Environment(\.networkPageScrolls) private var scrolls

    /// Makes the card for a ledger, with what is said under its rows of the places that do not show, and what choosing
    /// "Show all" does: with nothing to do there is no button.
    public init(
        _ ledger: NetworkLedger,
        fold: NetworkFold? = nil,
        notListed: [String] = [],
        showAll: (() -> Void)? = nil
    ) {
        self.ledger = ledger
        self.fold = fold
        self.notListed = notListed
        self.showAll = showAll
    }

    public var body: some View {
        NetworkCard { showsFirstSeen in
            NetworkHeaderView(showsFirstSeen: showsFirstSeen)
            if scrolls {
                LazyVStack(alignment: .leading, spacing: 0) { rows(showsFirstSeen: showsFirstSeen) }
            } else {
                VStack(alignment: .leading, spacing: 0) { rows(showsFirstSeen: showsFirstSeen) }
            }
            if fold != nil || !notListed.isEmpty {
                NetworkFoldRow(fold: fold, notListed: notListed, showAll: showAll)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(NetworkText.ledger)
    }

    private func rows(showsFirstSeen: Bool) -> some View {
        ForEach(ledger.entries) { entry in
            NetworkRowView(entry: entry, showsFirstSeen: showsFirstSeen)
        }
    }
}

/// The card's shape at the width it is given: with every column where there is room for each, and without First seen in
/// a narrower window (`NetworkLayout.showsFirstSeen`). The skeleton is drawn in it too, so its blocks stand where the
/// cells will.
struct NetworkCard<Content: View>: View {
    @ViewBuilder let content: (_ showsFirstSeen: Bool) -> Content

    var body: some View {
        let widest = NetworkLayout.firstSeenRowWidth
        ViewThatFits(in: .horizontal) {
            card(showsFirstSeen: true)
                .frame(minWidth: widest, idealWidth: widest, maxWidth: .infinity, alignment: .topLeading)
            card(showsFirstSeen: false)
        }
    }

    private func card(showsFirstSeen: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            content(showsFirstSeen)
        }
        .networkCard()
    }
}

extension View {
    /// The Network page's card: the System card at the width it is given, which clips what is inside it.
    func networkCard() -> some View {
        frame(maxWidth: .infinity, alignment: .topLeading)
            .systemCard()
            .clipShape(RoundedRectangle(cornerRadius: SightRadius.radiusLg, style: .continuous))
            .frameProbe("card")
    }
}

/// The card's last line (B9: at least 28 high, `padding: 0 16px`, `gap: 8px`, a hairline above): how many places are
/// listed and do not show, in `caption` and `ink-3`, with "Show all" at the trailing edge, and under it what is said of
/// the places the day does not list. So "all" always stands beside what it leaves out. The words wrap where they do
/// not fit and are never cut: they are counts.
///
/// The button is a word and not a box, as B9 draws it, as high as the least click target. It is drawn only where
/// choosing it does something.
struct NetworkFoldRow: View {
    let fold: NetworkFold?
    let notListed: [String]
    let showAll: (() -> Void)?

    var body: some View {
        HStack(spacing: SightSpacing.space2) {
            VStack(alignment: .leading, spacing: NetworkLayout.foldLineGap) {
                if let fold {
                    line(fold.words)
                        .frameProbe("fold.words")
                }
                ForEach(notListed.indices, id: \.self) { place in
                    line(notListed[place])
                        .frameProbe("fold.notListed.\(place)")
                }
            }
            .padding(.vertical, NetworkLayout.rowPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            if let words = fold?.showAll, let showAll {
                Button(action: showAll) {
                    Text(verbatim: words)
                        .sightType(.caption)
                        .underline()
                        .foregroundStyle(SightColor.ink2)
                        .fixedSize()
                        .frameProbe("fold.showAll.word")
                        .frame(minHeight: SightSize.sizeHit)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .frameProbe("fold.showAll")
            }
        }
        .padding(.horizontal, NetworkLayout.rowLeading)
        .frame(minHeight: SightSize.sizeRowCompact)
        .overlay(alignment: .top) {
            HairlineDivider()
                .frameProbe("fold.line")
        }
        .frameProbe("fold")
    }

    private func line(_ words: String) -> some View {
        Text(verbatim: words)
            .sightType(.caption)
            .foregroundStyle(SightColor.ink3)
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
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
