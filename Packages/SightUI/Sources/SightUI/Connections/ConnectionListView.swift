// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// The connections list (B10; views.md §15.8): the heading "Connections" with what they have in common as chips, a
/// card with a row for each connection, newest first, and a caption that says the order. It scrolls on its own.
///
/// Beside an open pane in a window too narrow for both, the list is one column (`showsHost` false): the time with the
/// verdict's glyph, since the list is of one destination or one session and the time is what tells its connections
/// apart; the far end stays in the row's help tag and in its VoiceOver reading.
///
/// The card is one stop for the keyboard: Up and Down move the selection and bring its row into view
/// (`ConnectionSelection.answering`). For VoiceOver it is one container named by the heading, each row one element and
/// a button that selects it. Nothing animates.
struct ConnectionListView: View {
    let list: ConnectionList
    let state: ConnectionSelection.State
    /// Whether a connection's pane is open beside the list.
    let isPaneOpen: Bool
    /// Whether the rows have room for the far end.
    let showsHost: Bool
    /// What a click on a row does.
    let onSelect: (ConnectionListItem.Identity) -> Void
    /// What a key does, and whether it did anything.
    let onKey: (ActivitySelection.Key) -> ConnectionSelection.Answer

    @Environment(\.connectionsScroll) private var scrolls
    @Environment(\.sightFormatter) private var formatter
    @FocusState private var isFocused: Bool

    /// The scroll target that is the top of the list.
    private static let top = "connections.top"

    var body: some View {
        if scrolls {
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    content(proxy)
                        .id(Self.top)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        } else {
            content(nil)
        }
    }

    private func content(_ proxy: ScrollViewProxy?) -> some View {
        VStack(alignment: .leading, spacing: ConnectionsLayout.listGap) {
            heading
            card(proxy)
            caption
        }
        .padding(ConnectionsLayout.listInsets)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var heading: some View {
        ConnectionFlowLayout(gap: SightSpacing.space2) {
            Text(verbatim: ConnectionsText.connections)
                .networkType(.caption, weight: NetworkStyle.label)
                .foregroundStyle(SightColor.ink3)
                .padding(.trailing, SightSpacing.space1)
                .accessibilityAddTraits(.isHeader)
                .frameProbe("list.heading")
            ForEach(Array(list.chips.enumerated()), id: \.offset) { place, chip in
                ConnectionChip(actor: chip.isAgent ? chip.actor : nil, text: chip.text.text)
                    .helpTag(chip.text.spoken)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(chip.text.spoken)
                    .frameProbe("list.chip.\(place)")
            }
        }
    }

    private func card(_ proxy: ScrollViewProxy?) -> some View {
        let shape = RoundedRectangle(cornerRadius: SightRadius.radiusLg, style: .continuous)
        return LazyVStack(alignment: .leading, spacing: 0) {
            ConnectionListHeader(showsHost: showsHost)
            ForEach(Array(list.items.enumerated()), id: \.element.id) { place, item in
                ConnectionListRow(
                    item: item,
                    now: list.now,
                    place: place,
                    showsHost: showsHost,
                    isSelected: item.id == state.selection
                ) {
                    onSelect(item.id)
                    isFocused = true
                }
            }
        }
        .systemCard()
        .clipShape(shape)
        .contentShape(.focusEffect, shape)
        .focusable(true, interactions: .edit)
        .focused($isFocused)
        .onKeyPress(.upArrow) { answer(.move(.previous), proxy) }
        .onKeyPress(.downArrow) { answer(.move(.next), proxy) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ConnectionsText.connections)
        .frameProbe("list.card")
    }

    /// The order, and what the limit left out, in `caption` and `ink-3`.
    private var caption: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: isPaneOpen ? ConnectionsText.newestFirstWithPane : ConnectionsText.newestFirst)
                .frameProbe("list.caption")
            if list.isCut {
                Text(verbatim: ConnectionsText.onlyNewest(formatter.count(list.items.count)))
                    .frameProbe("list.cut")
            }
        }
        .sightType(.caption)
        .foregroundStyle(SightColor.ink3)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Answers a key and, when it moved the selection, brings the row into view: the first with everything above it,
    /// any other no more than it needs.
    private func answer(_ key: ActivitySelection.Key, _ proxy: ScrollViewProxy?) -> KeyPress.Result {
        let answer = onKey(key)
        if answer.handled, let proxy, let selection = answer.state.selection {
            if selection == list.items.first?.id {
                proxy.scrollTo(Self.top, anchor: .top)
            } else {
                proxy.scrollTo(selection)
            }
        }
        return answer.handled ? .handled : .ignored
    }
}

/// The list's header (B10: `.tr.th`): 28 high on `surface-2`, the titles in `caption` and `ink-3`, each a header for
/// VoiceOver. The glyph's column has no title, as in the frame.
struct ConnectionListHeader: View {
    let showsHost: Bool

    var body: some View {
        HStack(spacing: ConnectionsLayout.cellGap) {
            title(ConnectionsText.columnTime)
                .frame(width: ConnectionsLayout.timeColumn, alignment: .leading)
                .frameProbe("header.time")
            if showsHost {
                title(ConnectionsText.columnRemoteHost)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frameProbe("header.host")
            }
        }
        .padding(.horizontal, ConnectionsLayout.rowSide)
        .frame(maxWidth: .infinity, minHeight: ConnectionsLayout.rowHeight, alignment: .leading)
        .background(SightColor.surface2)
        .frameProbe("header")
    }

    private func title(_ words: String) -> some View {
        Text(verbatim: words)
            .sightType(.caption)
            .foregroundStyle(SightColor.ink3)
            .lineLimit(1)
            .accessibilityAddTraits(.isHeader)
    }
}

/// One connection's row (B10: `.tr`), with a hairline at its top: at least 28 high, the time in `data-small` with its
/// day beneath when it is not today, the far end in `data-small`, and the verdict's glyph. Selected (`.tr.sel`), it is
/// drawn on `accent-soft`, and a glyph in `ink-3` in `ink-2`, which stays apart from the fill.
///
/// The far end is never cut: a host or an address wraps by character onto the lines it needs and the row grows, since
/// a cut at either end can fall inside the part that says whose it is (views.md §15.3, the same rule).
struct ConnectionListRow: View {
    let item: ConnectionListItem
    let now: Date
    /// The row's place in the list, for the frame checks' names.
    let place: Int
    let showsHost: Bool
    let isSelected: Bool
    /// What a click on the row, or VoiceOver's action, does.
    let onSelect: () -> Void

    @Environment(\.sightFormatter) private var formatter

    var body: some View {
        HStack(spacing: ConnectionsLayout.cellGap) {
            time
            if showsHost {
                Text(item.remote.text)
                    .sightType(ActivityStyle.cell(ConnectionListItem.style(item.remoteContent)))
                    .foregroundStyle(SightColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frameProbe("row.\(place).host")
            }
            glyph
        }
        .padding(.horizontal, ConnectionsLayout.rowSide)
        .padding(.vertical, ConnectionsLayout.rowPadding)
        .frame(maxWidth: .infinity, minHeight: ConnectionsLayout.rowHeight, alignment: .leading)
        // Inside the row, as the frame's border is, so that it adds no point.
        .overlay(alignment: .top) {
            HairlineDivider()
                .frameProbe("row.\(place).line")
        }
        .background(isSelected ? SightColor.accentSoft : .clear)
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .frameProbe("row.\(place)")
        .accessibilityElement(children: .ignore)
        .spoken(ConnectionsSpoken.row(item, now: now, formatter: formatter))
        .accessibilityAddTraits(ActivitySpoken.rowTraits(isSelected: isSelected))
        .accessibilityAction(.default, onSelect)
        .helpTag(showsHost ? nil : ConnectionsSpoken.narrowTag(item))
    }

    private var time: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: item.shownTime(formatter: formatter))
                .sightType(.dataSmall)
                .foregroundStyle(SightColor.ink)
            if let day = item.shownDay(now: now, formatter: formatter) {
                Text(verbatim: day)
                    .sightType(.caption)
                    .foregroundStyle(isSelected ? SightColor.ink2 : SightColor.ink3)
                    .frameProbe("row.\(place).day")
            }
        }
        .lineLimit(1)
        .frame(width: ConnectionsLayout.timeColumn, alignment: .leading)
        .frameProbe("row.\(place).time")
    }

    /// The verdict's glyph with its words as a help tag, which the row's own tag has in the one column; nothing in its
    /// column where nothing was decided.
    private var glyph: some View {
        let look = ConnectionVerdictLook(item.verdict)
        return Group {
            if let symbol = look.symbol {
                Image(systemName: symbol)
                    .font(.system(size: ConnectionsLayout.rowGlyph, weight: .semibold))
                    .foregroundStyle(isSelected && look.ink == SightColor.ink3 ? SightColor.ink2 : look.ink)
                    .frameProbe("row.\(place).glyph")
            } else {
                Color.clear
                    .frame(height: 0)
            }
        }
        .frame(width: ConnectionsLayout.glyphColumn)
        .helpTag(showsHost ? item.verdictText : nil)
    }
}
