// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The destinations ledger's sizes that are not tokens, each with the frame it comes from (B9; views.md §15.2). The
/// rest are tokens: the card is the System card (`.card`), a row is `size-row` high at least and an unrecognized row
/// `size-row-2`, the header `size-row-compact`, the gaps and padding the spacing scale.
enum NetworkLayout {
    // MARK: The columns (B9: `.nr`)

    /// The Category column (`.nr`: 148 px).
    static let categoryColumn: CGFloat = 148

    /// The Used by column (`.nr`: 76 px), which holds three marks.
    static let usedByColumn: CGFloat = 76

    /// The Data today column: 112, where `.nr` has 84, which only the frame's "13 MB" had to fit. An amount is never
    /// cut, and it stays on one line in every form from 1 KB up: the widest, "At least 999 MB sent", is 110 in
    /// `caption` (`NetworkFitTests`, every unit). "At least 999 bytes sent", 121.5, takes two. Of the 28 more than the
    /// frame's, 16 come from the Service column and 12 from Status.
    static let dataColumn: CGFloat = 112

    /// The First seen column: 112, where `.nr` has 104, which only the frame's 24-hour "New today, 09:26" had to fit.
    /// "New today, 9:26 AM" is 104.5 in `caption`, and the widest in US English, "New today, 12:59 PM", 111
    /// (`NetworkFitTests`); a longer one wraps at its comma.
    static let firstSeenColumn: CGFloat = 112

    /// The Status column: 108, where `.nr` has 120. The longest word on one line, "Stopped by you" with its glyph, is
    /// 104; "Held, answer not known", 145.5, takes two in either. The 12 are the Data today column's.
    static let statusColumn: CGFloat = 108

    /// The last column (`.nr`: 28 px): the chevron's, which the frame draws on every row and which 1× does not draw
    /// (the lead's ruling Q8). Its room is kept, so that no column moves when the depth does.
    static let disclosureColumn = SightSize.sizeHit

    /// Between the columns (`.nr`: `column-gap: 12px`).
    static let columnGap = SightSpacing.space3

    /// A row's padding before its first column (`.nr`: `padding: 0 8px 0 16px`).
    static let rowLeading = SightSpacing.space4

    /// A row's padding after its last column (`.nr`).
    static let rowTrailing = SightSpacing.space2

    /// The least the Service column keeps while First seen is shown (B9 is drawn at one width; a proposal): a window
    /// narrower than `firstSeenRowWidth` buys the room by sending First seen away. 160 holds a service's name and the
    /// start of its owner ("Toolchain telemetry" is about 125 pt in `body`).
    static let serviceMinimum: CGFloat = 160

    // MARK: Parts of a row

    /// A row of this form, at least (B9: `.nr` 36 px, the Unrecognized rows' `min-height: 44px`).
    static func rowHeight(_ form: NetworkRow.Form) -> CGFloat {
        form == .service ? SightSize.sizeRow : SightSize.sizeRow2
    }

    /// The header (`.nr.h`: 28 px).
    static let headerHeight = SightSize.sizeRowCompact

    /// What a row keeps above and below cells that make it grow past its height: `space-1`. The frame's rows have none,
    /// since its cells never outgrow them; here a title in words can take two lines at the smallest window, and it
    /// would touch the card's edge. A row at its own height is not changed by it.
    static let rowPadding = SightSpacing.space1

    /// Between the category's symbol and its name (`.cat`: `gap: 8px`).
    static let categoryGap = SightSpacing.space2

    /// The category's symbol box (`svg.ic`: 16 px).
    static let categorySymbol: CGFloat = 16

    /// The symbol drawn in that box: SF Symbols are drawn smaller than the box they are set in.
    static let categoryGlyph: CGFloat = 13

    /// Between the marks of Used by (`.who`: `gap: 6px`).
    static let usedByGap: CGFloat = 6

    /// How many places the Used by column has: three marks, or two and a count (B9: GitHub's three).
    static let usedByMarks = 3

    /// Between the status's glyph and its word (`.st`: `gap: 6px`).
    static let statusGap: CGFloat = 6

    /// The status's glyph. The frame's `.g` is a 12 px box with the glyph drawn in part of it; the SF Symbols fill
    /// their size, so 10 pt, as the verdict chip's (`ActivityLayout.chipGlyph`).
    static let statusGlyph: CGFloat = 10

    /// The line height of a host or an address that is a row's title (B9: `.t-data` with `line-height: 16px`).
    static let placeTitleLineHeight: CGFloat = 16

    // MARK: The page

    /// Around the page (B9: `.view`, 20 above and below, 24 at the sides), the content's insets.
    static let pageInsets = WindowLayout.contentInsets

    /// Between the parts of the page (B9: `.view`, `gap: 16px`): the banner, the day's sentences, the card and the
    /// closing line. F4's crops have 12, in a drawing smaller than a window.
    static let pageGap = SightSpacing.space4

    /// Between the day's sentence and the lines under it (`DayNotes`), which no frame draws.
    static let summaryGap = SightSpacing.space2

    /// Between the lines of the card's last row, where it has more than one.
    static let foldLineGap: CGFloat = 2

    /// The widest the words of a page with no card are before they wrap (F4: `max-width: 340px`).
    static let stateTextWidth: CGFloat = 340

    // MARK: The skeleton (F4, Loading)

    /// How many rows of blocks there are.
    static let skeletonRows = 6

    /// The two blocks in the header.
    static let skeletonHeaderWidths: [CGFloat] = [56, 48]

    /// The block of the category's name in each row, from the first.
    static let skeletonCategoryWidths: [CGFloat] = [96, 80, 112, 104, 72, 88]

    /// The service's in each row.
    static let skeletonServiceWidths: [CGFloat] = [120, 152, 88, 136, 104, 128]

    /// The amount's in each row.
    static let skeletonAmountWidths: [CGFloat] = [48, 40, 48, 36, 48, 40]

    /// The status's block.
    static let skeletonStatusWidth: CGFloat = 64

    // MARK: Narrow windows

    /// The widest the columns need with every column drawn and the Service column at its floor: the narrowest row that
    /// shows First seen (840).
    static var firstSeenRowWidth: CGFloat {
        let columns = [categoryColumn, usedByColumn, dataColumn, firstSeenColumn, statusColumn, disclosureColumn]
        return rowLeading + rowTrailing + columns.reduce(0, +) + serviceMinimum + CGFloat(columns.count) * columnGap
    }

    /// Whether a row of `width` shows First seen. In a window too narrow for every column it leaves the table, and
    /// who, what, how much and what was decided stay (a proposal, for the owner's look; the lead's ruling for a
    /// narrow window follows Activity's, views.md §13.10). The words stay in the row's VoiceOver reading.
    static func showsFirstSeen(width: CGFloat) -> Bool {
        width >= firstSeenRowWidth
    }

    /// The columns' widths, in B9's order (Category, Service, Used by, Data today, First seen when shown, Status, the
    /// chevron's), for a row of `width` with its padding and the gaps between columns: every column at its own width
    /// and the Service column the room left.
    static func columns(width: CGFloat, showsFirstSeen: Bool) -> [CGFloat] {
        let after = [usedByColumn, dataColumn] + (showsFirstSeen ? [firstSeenColumn] : [])
            + [statusColumn, disclosureColumn]
        // The columns are Category, Service and those after it, so there is one gap for each of Service and them.
        let gaps = CGFloat(after.count + 1) * columnGap
        let service = max(0, width - rowLeading - rowTrailing - categoryColumn - after.reduce(0, +) - gaps)
        return [categoryColumn, service] + after
    }

    /// The columns' widths for a row of `width`, with First seen shown or not as `showsFirstSeen(width:)` says.
    static func columns(width: CGFloat) -> [CGFloat] {
        columns(width: width, showsFirstSeen: showsFirstSeen(width: width))
    }
}

/// The sizes of the list by program (views.md §15.9), which no frame draws. They are B9's and the Agents list's where
/// those have one, and else come from the spacing scale.
extension NetworkLayout {
    /// The Used by column: the chevron, the mark, the gaps after them, and 192 for the name, which holds "Claude Code
    /// Helper" on one line and "A program left over from Claude Code's session" on two.
    static let programUsedByColumn = AgentsLayout.chevron + programLine + 2 * programGap + 192

    /// The Last seen column, which holds "12:59 PM" on one line.
    static let programLastSeenColumn: CGFloat = 72

    /// The first line of every cell, as high as the mark, so that the mark, the name, the count and the time stand on
    /// one line however many lines each has.
    static let programLine = ActivityLayout.tile

    /// Above the first line and below the last: with one line a row is `size-row` high.
    static let programPadding = SightSpacing.space2

    /// After the chevron and after the mark.
    static let programGap = SightSpacing.space2

    /// Between the lines of the Address column.
    static let programLineGap: CGFloat = 2

    /// The columns' widths (Used by, Address, Last seen) for a row of `width`: the Address column has the room left,
    /// 336 at the smallest window, where the longest address is on one line.
    static func programColumns(width: CGFloat) -> [CGFloat] {
        let address = width - 2 * rowLeading - 2 * columnGap - programUsedByColumn - programLastSeenColumn
        return [programUsedByColumn, max(0, address), programLastSeenColumn]
    }
}

/// How the ledger sets its words, where a frame's style is not a token's own.
enum NetworkStyle {
    /// The category's name (B9: `.lbl`, 11/14 at weight 600): `caption` at weight 600. No token pairs them.
    static let label = TypeStyle.Weight.semibold

    /// The type of a title: `body` for words, the frame's `t-data` with a 16 pt line for a host or an address (B9's
    /// Unrecognized rows).
    static func title(_ content: NetworkRow.Content) -> (type: TypeStyle, lineHeight: CGFloat) {
        switch content {
        case .words: (.body, TypeStyle.body.lineHeight)
        case .host, .address: (.data, NetworkLayout.placeTitleLineHeight)
        }
    }

    /// The type of the second line: `caption` for words (B9: `t-caption`), `data-small` for a host or an address.
    static func detail(_ content: NetworkRow.Content) -> TypeStyle {
        content == .words ? .caption : .dataSmall
    }

    /// How many lines a title or a second line of a place may take, and so when it is cut (the fix round): words wrap
    /// to two and are then cut at their end; **a host and an address have no limit and are never cut**, since a
    /// registrable domain can be as long as its registrant chose (one label up to 63 characters, a domain longer than
    /// 40 shown whole) and a cut anywhere can fall inside it. "Another account on this Mac" is about 174 pt in `body`,
    /// more than the Service column holds at the smallest window (148), and a cut would hide whose connection it is;
    /// the row grows by the lines it needs (a proposal, views.md §15.3). A service's line is one line, and its owner
    /// gives way first.
    static func lines(_ content: NetworkRow.Content) -> Int? {
        content == .words ? 2 : nil
    }

    /// The web page explanation under "Not kept" needs three lines in a 148 or 160 pt column.
    static func detailLines(_ row: NetworkRow) -> Int? {
        row.group.kind == .notKept && row.detailContent == .words ? 3 : lines(row.detailContent)
    }
}

extension View {
    /// `sightType(_:)` at another weight: the style's own family, size and line height, with tabular figures.
    func networkType(_ style: TypeStyle, weight: TypeStyle.Weight) -> some View {
        font(.system(size: style.size, weight: weight.fontWeight, design: style.family.design))
            .lineHeight(.exact(points: style.lineHeight))
            .monospacedDigit()
    }
}
