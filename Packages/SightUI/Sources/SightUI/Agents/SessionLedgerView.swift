// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// Who a session talked to (B7: "Talked to"), or on a day only looked at what it was connected to: the title with
/// its caption, a row a destination grouped by category, a line for the rows out of sight with "Show all", which draws
/// every row in its place, and the ledger's notes under a hairline, or in the rows' place where there is none.
///
/// The rows are the ledger's, in its order. "Show all" is drawn only while a row is out of sight, and it does not come
/// back: the page has nothing to gain from hiding them again.
struct SessionLedgerView: View {
    let ledger: AgentSessionLedger

    @State private var showsAll: Bool

    @Environment(\.agentsScrolls) private var scrolls

    init(ledger: AgentSessionLedger, showsAll: Bool = false) {
        self.ledger = ledger
        _showsAll = State(initialValue: showsAll)
    }

    var body: some View {
        let shown = ledger.shown(all: showsAll)
        VStack(alignment: .leading, spacing: 0) {
            SessionCardTitle(title: SessionText.title(ledger.title), caption: ledger.caption)
                .frameProbe("ledger.title")
                .padding(.horizontal, SessionLayout.rowPadding)
                .padding(.bottom, SessionLayout.ledgerTitleBottom)
            if scrolls {
                LazyVStack(alignment: .leading, spacing: 0) { rows(shown.entries) }
            } else {
                VStack(alignment: .leading, spacing: 0) { rows(shown.entries) }
            }
            if shown.hidden > 0 {
                SessionFoldRow(words: shown.words, hidden: shown.hidden, total: ledger.rows.count) { showsAll = true }
            }
            if !ledger.notes.isEmpty {
                if !ledger.rows.isEmpty {
                    HairlineDivider()
                        .frameProbe("notes.line")
                }
                SessionNotes(notes: ledger.notes)
                    .frameProbe("notes")
            }
        }
        .padding(.top, SessionLayout.ledgerTop)
        .padding(.bottom, SessionLayout.ledgerBottom)
        .frame(maxWidth: .infinity, alignment: .leading)
        .systemCard()
        .frameProbe("ledger")
        .accessibilityElement(children: .contain)
        .accessibilityLabel(SessionText.title(ledger.title))
    }

    private func rows(_ entries: [AgentSessionLedger.Entry]) -> some View {
        ForEach(entries) { entry in
            VStack(spacing: 0) {
                if entry.startsGroup {
                    HairlineDivider()
                        .frameProbe("row.\(entry.place).line")
                }
                SessionRowView(
                    row: entry.row, columns: ledger.columns, namesGroup: entry.startsGroup, place: entry.place
                )
            }
        }
    }
}

/// A row of the ledger (B7: `124px minmax(0, 1fr) 84px 112px`, 12 apart): the category on its group's first row in
/// `caption` and `ink-3`; the status's glyph and the destination, a name in `body` or a host or an address in
/// `data-small`, with what goes with it after it, as the destinations card draws a service and its owner
/// (`NetworkServiceCell.line`); the status's word in `caption`; and how much moved in `caption` and `ink-2` at the
/// trailing edge.
///
/// A column the ledger does not have is not there, and leaves its room to the name: the category's, the status's with
/// its glyph, the amount's.
///
/// Nothing in a row is cut: what does not fit wraps, and the row grows. New, Held and Stopped are in their color at
/// weight 600 with a glyph and a word; every other status is neutral. One element for VoiceOver.
struct SessionRowView: View {
    let row: AgentSessionRow
    let columns: AgentSessionLedger.Columns
    let namesGroup: Bool
    let place: Int

    var body: some View {
        HStack(spacing: SessionLayout.rowGap) {
            if columns.category {
                category
            }
            name
            if columns.status {
                status
            }
            if columns.amount {
                amount
            }
        }
        .padding(.horizontal, SessionLayout.rowPadding)
        .padding(.vertical, SessionLayout.rowVertical)
        .frame(maxWidth: .infinity, minHeight: SessionLayout.rowHeight)
        .frameProbe("row.\(place)")
        .sessionElement(SessionSpoken.row(row, columns))
    }

    /// The category, on the first row of its group.
    private var category: some View {
        Text(verbatim: namesGroup ? row.group.title : "")
            .sightType(.caption)
            .foregroundStyle(SightColor.ink3)
            .agentsWrapped()
            .frame(width: SessionLayout.categoryWidth, alignment: .leading)
            .frameProbe("row.\(place).category")
    }

    /// The status's word.
    private var status: some View {
        Text(verbatim: row.statusText)
            .networkType(.caption, weight: row.status.weight)
            .foregroundStyle(row.status.ink)
            .agentsWrapped()
            .frameProbe("row.\(place).word")
            .frame(width: SessionLayout.statusWidth, alignment: .leading)
            .frameProbe("row.\(place).status")
    }

    /// How much moved.
    private var amount: some View {
        Text(verbatim: row.amount)
            .sightType(.caption)
            .foregroundStyle(SightColor.ink2)
            .multilineTextAlignment(.trailing)
            .agentsWrapped()
            .frame(width: SessionLayout.amountWidth, alignment: .trailing)
            .frameProbe("row.\(place).amount")
    }

    /// The status's glyph. A status with none keeps its space, so that names line up.
    private var glyph: some View {
        Group {
            if let symbol = row.status.symbol {
                Image(systemName: symbol)
                    .font(.system(size: NetworkLayout.statusGlyph, weight: .semibold))
                    .foregroundStyle(row.status.ink)
                    .frameProbe("row.\(place).glyph")
            } else {
                Color.clear
            }
        }
        .frame(width: SessionLayout.statusGlyphBox, height: SessionLayout.statusGlyphBox)
    }

    /// The glyph and the destination.
    private var name: some View {
        HStack(spacing: SessionLayout.statusGlyphGap) {
            if columns.status {
                glyph
            }
            Text(NetworkServiceCell.line(title: row.name, owner: row.detail))
                .sightType(row.content == .words ? .body : .dataSmall)
                .foregroundStyle(SightColor.ink)
                .agentsWrapped()
                .frame(maxWidth: .infinity, alignment: .leading)
                .frameProbe("row.\(place).name")
        }
    }
}

/// What the rows leave out or cannot say, one line under another in `caption` and `ink-2`, as the destinations page has
/// its own (`NetworkNotes`), with a name in one set apart as in a cell. No frame draws them. Each wraps where it does
/// not fit, and is one element for VoiceOver.
struct SessionNotes: View {
    let notes: [AgentWords]

    var body: some View {
        VStack(alignment: .leading, spacing: NetworkLayout.noteGap) {
            ForEach(notes.indices, id: \.self) { place in
                Text(notes[place].drawn(.caption))
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink2)
                    .agentsWrapped()
                    .frameProbe("note.\(place)")
                    .accessibilityLabel(notes[place].spoken)
            }
        }
        .padding(.horizontal, SessionLayout.rowPadding)
        .padding(.vertical, SessionLayout.rowVertical)
        .frame(maxWidth: .infinity, minHeight: SessionLayout.rowHeight, alignment: .leading)
    }
}

/// The line for the rows out of sight (B7: "6 more, all in scope." and an underlined "Show all 14"): the fold's words,
/// or how many rows are not shown where they would not be true, and a button that is a word and not a box, as the frame
/// draws it, as high as the least click target.
struct SessionFoldRow: View {
    let words: String?
    let hidden: Int
    let total: Int
    let showAll: () -> Void

    @Environment(\.sightFormatter) private var formatter

    var body: some View {
        VStack(spacing: 0) {
            HairlineDivider()
                .frameProbe("fold.line")
            HStack(spacing: SightSpacing.space2) {
                Text(verbatim: words ?? AgentsText.moreRows(formatter.count(hidden), isOne: hidden == 1))
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink3)
                    .agentsWrapped()
                    .frameProbe("fold.words")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: showAll) {
                    Text(verbatim: AgentsText.showAll(formatter.count(total)))
                        .sightType(.caption)
                        .underline()
                        .foregroundStyle(SightColor.ink2)
                        .fixedSize()
                        .frameProbe("fold.word")
                        .frame(minHeight: SightSize.sizeHit)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .frameProbe("fold.button")
            }
            .padding(.horizontal, SessionLayout.rowPadding)
            .frame(minHeight: SessionLayout.rowHeight)
            .frameProbe("fold")
        }
    }
}
