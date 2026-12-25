// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// What stands in the space before a row's mark, where anything in the timeline opens.
enum ActivityChevron {
    /// No space: nothing in the timeline opens, and the rows are as B3 has them.
    case none
    /// The space, on a row that does not open itself.
    case space
    case closed
    case open
}

/// One line of the timeline (B3: `.ln`): the actor's mark, the sentence and the time, at least `size-row` high, with
/// `space-4` before and after and `space-3` between the parts. The sentence is `ActivityStyle.sentence`, `body`, in
/// `ink` on one line, cut at its end where the row is too narrow (`.trunc`), each name in `ActivityStyle.name`; a lead
/// word ("Stopped:") is in its notice's color at weight 600, after its glyph in the same color (`ActivityLead`). The
/// time is `caption` in `ink-3`, set to the trailing edge of its column (`ActivityLayout.timeWidth`).
///
/// A line that stands for several addresses is a button, as a program of Network's list is: a chevron, `surface-3`
/// under the pointer, and the addresses in place under it, so that nothing it already shows moves (views.md §13.8).
///
/// One element for VoiceOver: the plain reading, then the time (`ActivitySpoken.line`); the glyph is not read, since
/// the lead word is in the reading. Each address under an open line is an element of its own. Nothing animates.
struct ActivityRow: View {
    let line: ActivityLine
    let now: Date
    /// The row's place in the list, for the frame checks' names.
    let place: Int
    /// Whether anything in the timeline opens, so that the rows keep a chevron's space.
    var hasChevrons = false
    var isOpen = false
    var toggle: () -> Void = {}

    @Environment(\.sightFormatter) private var formatter
    @State private var isHovered = false

    var body: some View {
        let spoken = ActivitySpoken.line(line, now: now, formatter: formatter, isOpen: isOpen)
        if let addresses = line.addresses {
            VStack(alignment: .leading, spacing: 0) {
                // The button is the element: one put in its place would be read and could not be pressed.
                Button(action: toggle) {
                    summary(isOpen ? .open : .closed)
                        .background(isHovered ? SightColor.surface3 : .clear)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { isHovered = $0 }
                .spoken(spoken)
                if isOpen {
                    ActivityAddressRows(addresses: addresses, now: now, place: place)
                }
            }
        } else {
            summary(hasChevrons ? .space : .none)
                .accessibilityElement(children: .ignore)
                .spoken(spoken)
        }
    }

    private func summary(_ chevron: ActivityChevron) -> some View {
        ActivityRowLayout(
            place: place, time: line.shownTime(now: now, formatter: formatter), chevron: chevron
        ) {
            ActivityActorMark(actor: line.actor)
        } sentence: {
            HStack(spacing: SightSpacing.space1) {
                if line.hasLead, let notice = line.notice {
                    Image(systemName: ActivityLead.symbol(notice))
                        .font(ActivityLead.style.font)
                        .foregroundStyle(ActivityLead.color(notice))
                        .accessibilityHidden(true)
                        .frameProbe("row.\(place).lead")
                }
                Text(line.text)
                    .sightType(ActivityStyle.sentence)
                    .foregroundStyle(SightColor.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frameProbe("row.\(place).sentence")
            }
        }
    }
}

/// The addresses under an open line, each with when it was seen, from the sentence's own edge: the address in `data`
/// and `ink-2`, the times in `caption` and `ink-3` on one edge down the list, and how many more there are. An address
/// is never cut.
struct ActivityAddressRows: View {
    let addresses: ActivityAddresses
    let now: Date
    let place: Int

    @Environment(\.sightFormatter) private var formatter

    var body: some View {
        Grid(
            alignment: .leadingFirstTextBaseline,
            horizontalSpacing: SightSpacing.space4,
            verticalSpacing: ActivityLayout.addressGap
        ) {
            ForEach(Array(addresses.listed.enumerated()), id: \.element.text) { index, address in
                // The address says the whole row: what is set on a grid's row is set on each of its cells.
                GridRow {
                    Text(verbatim: address.text)
                        .sightType(.data)
                        .foregroundStyle(SightColor.ink2)
                        .fixedSize()
                        .spoken(ActivitySpoken.address(address, now: now, formatter: formatter))
                        .frameProbe("row.\(place).address.\(index)")
                    words(address.shownTime(now: now, formatter: formatter))
                        .accessibilityHidden(true)
                        .frameProbe("row.\(place).address.\(index).time")
                }
            }
            if let more = addresses.more {
                GridRow {
                    words(more)
                        .frameProbe("row.\(place).more")
                        .gridCellColumns(2)
                }
            }
        }
        .padding(.leading, Self.leading)
        .padding(.trailing, SightSpacing.space4)
        .padding(.bottom, ActivityLayout.belowAddresses)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frameProbe("row.\(place).addresses")
    }

    /// Where the sentence starts in a row with a chevron's space.
    private static let leading = SightSpacing.space4 + ActivityLayout.chevronSpace + ActivityLayout.tile
        + SightSpacing.space3

    private func words(_ words: String) -> some View {
        Text(verbatim: words)
            .sightType(.caption)
            .foregroundStyle(SightColor.ink3)
            .fixedSize()
    }
}

/// The line for a gap in what Sight could see (views.md §13.8): a neutral mark with an ellipsis, the sentence in
/// `body` and `ink-2`, so that it reads as a note about Sight beside what the actors did, and the time the gap ended.
/// One element for VoiceOver: the sentence, then the time.
struct ActivityGapRow: View {
    let gap: ActivityGapLine
    let now: Date
    let place: Int
    var hasChevrons = false

    @Environment(\.sightFormatter) private var formatter

    var body: some View {
        let time = formatter.timestamp(gap.time, now: now)
        ActivityRowLayout(place: place, time: time, chevron: hasChevrons ? .space : .none) {
            ActivityActorMark(actor: .other, symbol: ActivityActorMark.Symbol.gap)
        } sentence: {
            Text(verbatim: gap.text)
                .sightType(ActivityStyle.sentence)
                .foregroundStyle(SightColor.ink2)
                .lineLimit(1)
                .truncationMode(.tail)
                .frameProbe("row.\(place).sentence")
        }
        .accessibilityElement(children: .ignore)
        .spoken(ActivitySpoken.gap(gap, now: now, formatter: formatter))
    }
}

/// A row's three parts in B3's places: the mark, the sentence in the room left, and the time at the trailing edge of
/// its column, after a chevron or its space where the timeline has any.
private struct ActivityRowLayout<Mark: View, Sentence: View>: View {
    let place: Int
    let time: String
    let chevron: ActivityChevron
    @ViewBuilder let mark: () -> Mark
    @ViewBuilder let sentence: () -> Sentence

    var body: some View {
        HStack(spacing: SightSpacing.space3) {
            ActivityChevronSpace(chevron: chevron, probe: "row.\(place)")
            mark()
                .frameProbe("row.\(place).mark")
            sentence()
                .frame(maxWidth: .infinity, alignment: .leading)
                .frameProbe("row.\(place).sentenceColumn")
            Text(verbatim: time)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink3)
                .lineLimit(1)
                .frameProbe("row.\(place).time")
                .frame(width: ActivityLayout.timeWidth, alignment: .trailing)
                .frameProbe("row.\(place).timeColumn")
        }
        .padding(.horizontal, SightSpacing.space4)
        .frame(maxWidth: .infinity, minHeight: SightSize.sizeRow)
        .frameProbe("row.\(place)")
    }
}

/// The chevron of a row or an hour that opens (B6: `.g.chev.ink3`, 12 pt), its space, or nothing.
struct ActivityChevronSpace: View {
    let chevron: ActivityChevron
    let probe: String

    var body: some View {
        switch chevron {
        case .none:
            EmptyView()
        case .space:
            Color.clear
                .frame(width: AgentsLayout.chevron, height: 1)
        case .closed, .open:
            Image(systemName: chevron == .open ? "chevron.down" : "chevron.right")
                .font(.system(size: AgentsLayout.chevron, weight: .semibold))
                .foregroundStyle(SightColor.ink3)
                .accessibilityHidden(true)
                .frameProbe("\(probe).chevron")
                .frame(width: AgentsLayout.chevron)
        }
    }
}
