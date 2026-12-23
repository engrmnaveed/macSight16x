// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// The group's symbol and name, on the first row of a group (B9: `.cat`): the symbol in `ink-2` in a 16 pt box, 8 from
/// the name, which is `caption` at weight 600 in `ink-3` (`.lbl`), on one line.
struct NetworkCategoryCell: View {
    let group: NetworkGroup
    let place: Int

    var body: some View {
        HStack(spacing: NetworkLayout.categoryGap) {
            Image(systemName: group.kind.symbol)
                .font(.system(size: NetworkLayout.categoryGlyph))
                .foregroundStyle(SightColor.ink2)
                .frame(width: NetworkLayout.categorySymbol, height: NetworkLayout.categorySymbol)
                .accessibilityHidden(true)
                .frameProbe("row.\(place).symbol")
            Text(verbatim: group.title)
                .networkType(.caption, weight: NetworkStyle.label)
                .foregroundStyle(SightColor.ink3)
                .lineLimit(1)
                .truncationMode(.tail)
                .frameProbe("row.\(place).category")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Marks the owner's run in a service's drawn line, so a test finds the run without reading the text.
enum NetworkOwnerRun: AttributedStringKey {
    typealias Value = Bool
    static let name = "sight.network.owner"
}

/// The Service column (B9: `p.trunc`, or the Unrecognized rows' two lines).
///
/// A service's row (`form == .service`) is one line: the name in `body` and `ink`, then a space and what goes with it
/// in `caption` and `ink-3`, cut at its end so that the name stays and the owner goes first. A place's row is a title
/// over a second line: the title a host in `data`, an address in `data` or words in `body`, the second line `caption`
/// and `ink-2` (words) or `data-small` and `ink-2` (a host or an address). Each takes the lines its content allows
/// (`NetworkStyle.lines`) and the row grows to hold them: words two, then cut at their end; a host and an address as
/// many as they need, never cut. The words come from the row's values and are drawn as they are,
/// never read as a key or as Markdown. Each line that can be cut carries its whole plain reading as its help tag.
struct NetworkServiceCell: View {
    let row: NetworkRow
    let help: NetworkHelp
    let place: Int

    var body: some View {
        switch row.form {
        case .service:
            Text(Self.line(title: row.title, owner: row.detail))
                .sightType(.body)
                .foregroundStyle(SightColor.ink)
                .lineLimit(1)
                .truncationMode(.tail)
                .helpTag(help.service)
                .frameProbe("row.\(place).service")
        case .place:
            VStack(alignment: .leading, spacing: 0) {
                let title = NetworkStyle.title(row.titleContent)
                Text(row.title.text)
                    .sightType(title.type, lineHeight: title.lineHeight)
                    .foregroundStyle(SightColor.ink)
                    .lineLimit(NetworkStyle.lines(row.titleContent))
                    .fixedSize(horizontal: false, vertical: true)
                    .truncationMode(.tail)
                    .helpTag(help.title)
                    .frameProbe("row.\(place).title")
                if let detail = row.detail {
                    Text(detail.text)
                        .sightType(NetworkStyle.detail(row.detailContent))
                        .foregroundStyle(SightColor.ink2)
                        .lineLimit(NetworkStyle.lines(row.detailContent))
                        .fixedSize(horizontal: false, vertical: true)
                        .truncationMode(.tail)
                        .helpTag(help.detail)
                        .frameProbe("row.\(place).detail")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frameProbe("row.\(place).service")
        }
    }

    /// A service's line: the name, a space, then the owner in `caption` and `ink-3`. The owner's run is marked.
    nonisolated static func line(title: ActivityCellText, owner: ActivityCellText?) -> AttributedString {
        var line = title.text
        guard let owner else { return line }
        var rest = owner.text
        rest.font = TypeStyle.caption.font
        rest.foregroundColor = SightColor.ink3
        rest[NetworkOwnerRun.self] = true
        line.append(AttributedString(" "))
        line.append(rest)
        return line
    }
}

/// The Used by column (B9: `.who`): the users' marks, 6 apart, up to three, or two and a count in `caption` and
/// `ink-3` when there are more ("+2", or "63+" for at least as many). The marks are `ActivityActorMark`, hidden from
/// VoiceOver as the timeline's are: the row's reading names the users.
struct NetworkUsersCell: View {
    let users: NetworkRow.Users
    let place: Int

    @Environment(\.sightFormatter) private var formatter

    var body: some View {
        let shown = users.shown
        HStack(spacing: NetworkLayout.usedByGap) {
            ForEach(Array(shown.marks.enumerated()), id: \.offset) { mark, actor in
                ActivityActorMark(actor: actor)
                    .frameProbe("row.\(place).mark.\(mark)")
            }
            if shown.rest > 0 {
                Text(verbatim: Self.count(shown.rest, isAtLeast: users.isAtLeast, formatter))
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink3)
                    .lineLimit(1)
                    .accessibilityHidden(true)
                    .frameProbe("row.\(place).more")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frameProbe("row.\(place).usedBy")
    }

    /// The count beside the marks: "+2", or "63+" where there are at least that many.
    nonisolated static func count(_ rest: Int, isAtLeast: Bool, _ formatter: SightFormatter) -> String {
        let count = formatter.count(rest)
        return isAtLeast ? NetworkText.atLeastMoreUsers(count) : NetworkText.moreUsers(count)
    }
}

/// The Data today column (B9): at the column's trailing edge, a size in `body` and `ink` (`t-body`); "At least 14 MB"
/// in `caption` and `ink`; "Nothing sent" in `caption` and `ink-2` (`t-caption ink2`); "Not known" in `caption` and
/// `ink-3`, since a word takes the text style and what is not known is quiet. Tabular figures. An amount is never cut:
/// one wider than the column wraps, which in the copy guide's forms is only what was sent of less than 1 KB ("At least
/// 999 bytes sent"), with its number and its unit on one line, and the row grows if it has to.
struct NetworkAmountCell: View {
    let amount: NetworkAmount
    let place: Int

    /// An amount's words as they are drawn: the space after a number is a no-break one, so that no line ends between
    /// the number and its unit. The words come from Sight's own formatter and sentences; none of them was observed.
    static func held(_ text: String) -> String {
        var last: Character?
        return String(text.map { character in
            defer { last = character }
            return character == " " && last?.isNumber == true ? "\u{A0}" : character
        })
    }

    var body: some View {
        Text(verbatim: Self.held(amount.text))
            .sightType(amount.kind == .exact ? .body : .caption)
            .foregroundStyle(Self.ink(amount.kind))
            .lineLimit(nil)
            .multilineTextAlignment(.trailing)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .frameProbe("row.\(place).data")
    }

    /// The color of an amount's words.
    static func ink(_ kind: NetworkAmount.Kind) -> Color {
        switch kind {
        case .exact, .atLeast: SightColor.ink
        case .nothingSent: SightColor.ink2
        case .notKnown: SightColor.ink3
        }
    }
}

/// The First seen column (B9: `t-caption ink2`): one line for every first-seen words the US English formats give, and
/// up to two when they are longer, wrapping at the comma rather than cutting a time. The time's day period is held to
/// its digits by the formatter's no-break space.
struct NetworkFirstSeenCell: View {
    let words: String
    let place: Int

    var body: some View {
        Text(verbatim: words)
            .sightType(.caption)
            .foregroundStyle(SightColor.ink2)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frameProbe("row.\(place).firstSeen")
    }
}

/// The Status column (B9: `.st`): the glyph and the word, 6 apart, in `caption`; In scope, Allowed and Seen only in
/// `ink-3`, New, Held and Stopped in their color at weight 600. The glyph is hidden from VoiceOver: the word says the
/// status, so it is never told by color or shape alone.
///
/// A status is never cut: "Held, answer not known" cut at its end would read as an answer. It is wider than the column
/// and wraps onto two lines, which a row of either height holds.
struct NetworkStatusCell: View {
    let status: NetworkStatus
    let text: String
    let place: Int

    var body: some View {
        HStack(spacing: NetworkLayout.statusGap) {
            if let symbol = status.symbol {
                Image(systemName: symbol)
                    .font(.system(size: NetworkLayout.statusGlyph, weight: .semibold))
                    .accessibilityHidden(true)
                    .frameProbe("row.\(place).glyph")
            }
            Text(verbatim: text)
                .networkType(.caption, weight: status.weight)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .frameProbe("row.\(place).word")
        }
        .foregroundStyle(status.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frameProbe("row.\(place).status")
    }
}
