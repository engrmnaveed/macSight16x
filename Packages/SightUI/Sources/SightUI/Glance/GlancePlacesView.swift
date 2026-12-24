// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The places of an open row (A3 §3): "Today" over them where their figures are of today alone, up to three places with
/// a line above each, and a line for the rest that opens the window at Agents.
///
/// **Nothing is cut**: a host cut anywhere can read as another one, and a figure cut is a wrong one. The frame's one
/// line for each place is drawn while every place of the row fits on one; where one does not, all of them take the next
/// form, so that the block reads as one list (`GlancePlaceForm`).
struct GlancePlacesView: View {
    let places: GlancePlaces
    let openAgents: (@MainActor () -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let period = places.period {
                Text(verbatim: period)
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink3)
                    .agentsWrapped()
                    .frameProbe("places.period")
                    .padding(.bottom, SightSpacing.space1)
            }
            if !places.rows.isEmpty {
                ViewThatFits(in: .horizontal) {
                    rows(.oneLine)
                    rows(.detailUnder)
                    rows(.stacked)
                }
            }
            if let more = places.more {
                HairlineDivider()
                GlanceMorePlaces(words: more, openAgents: openAgents)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func rows(_ form: GlancePlaceForm) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(places.rows.enumerated()), id: \.offset) { place, row in
                HairlineDivider()
                    .frameProbe("place.\(place).divider")
                GlancePlaceRowView(row: row, place: place, form: form)
            }
        }
        .frameProbe("places.\(form)")
    }
}

/// How the places of an open row are laid out, widest first.
enum GlancePlaceForm: Sendable, Hashable {
    /// The frame's: the name, what goes with it and the amounts on one line.
    case oneLine
    /// The name and the amounts on one line, and what goes with the name under them.
    case detailUnder
    /// The name, what goes with it and the amounts, each under the one before. The first two wrap, and the amounts take
    /// a line each where they do not fit on one.
    case stacked
}

/// A place of an open row (A3), at least `size-row-compact` high: a service's name in `body`, or a host or an address
/// in `data`; what goes with it in `ink-3`; and what came and went, each with its arrow, in `data-small` and `ink-2`.
/// An amount that is not known draws nothing. One element for VoiceOver.
struct GlancePlaceRowView: View {
    let row: GlancePlaceRow
    let place: Int
    let form: GlancePlaceForm

    var body: some View {
        Group {
            switch form {
            case .oneLine:
                HStack(alignment: .firstTextBaseline, spacing: GlanceActorsLayout.placeGap) {
                    title
                        .fixedSize()
                    detail
                        .fixedSize()
                    trailingAmounts
                }
            case .detailUnder:
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: GlanceActorsLayout.placeGap) {
                        title
                            .fixedSize()
                        trailingAmounts
                    }
                    detail
                        .agentsWrapped()
                }
            case .stacked:
                VStack(alignment: .leading, spacing: 0) {
                    title
                        .agentsWrapped()
                    detail
                        .agentsWrapped()
                    if row.received != nil || row.sent != nil {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: GlanceActorsLayout.placeGap) { amounts }
                            VStack(alignment: .leading, spacing: 0) { amounts }
                        }
                    }
                }
            }
        }
        .padding(.vertical, SightSpacing.space1)
        .frame(maxWidth: .infinity, minHeight: SightSize.sizeRowCompact, alignment: .leading)
        .frameProbe("place.\(place)")
        .accessibilityElement(children: .ignore)
        .spoken(GlanceSpoken.place(row))
    }

    private var title: some View {
        let style = NetworkStyle.title(row.titleContent)
        return Text(row.title.text)
            .sightType(style.type, lineHeight: style.lineHeight)
            .foregroundStyle(SightColor.ink)
            .frameProbe("place.\(place).title")
    }

    @ViewBuilder private var detail: some View {
        if let detail = row.detail {
            Text(detail.text)
                .sightType(NetworkStyle.detail(row.detailContent))
                .foregroundStyle(SightColor.ink3)
                .frameProbe("place.\(place).detail")
        }
    }

    /// The amounts at the row's trailing edge, one gap after what is before them at the least.
    private var trailingAmounts: some View {
        HStack(alignment: .firstTextBaseline, spacing: GlanceActorsLayout.placeGap) { amounts }
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    /// What came, then what went. What went keeps its column while the amounts stand at the trailing edge.
    @ViewBuilder private var amounts: some View {
        if let received = row.received {
            amount(.received, received)
                .frameProbe("place.\(place).received")
        }
        if let sent = row.sent {
            amount(.sent, sent)
                .frame(minWidth: form == .stacked ? 0 : GlanceActorsLayout.sentWidth, alignment: .trailing)
                .frameProbe("place.\(place).sent")
        }
    }

    private func amount(_ direction: VitalRateLine.Direction, _ words: String) -> some View {
        Text(verbatim: Self.drawn(direction, words))
            .sightType(.dataSmall)
            .foregroundStyle(SightColor.ink2)
            .fixedSize()
    }

    /// An amount as it is drawn: its arrow and its words, held together.
    nonisolated static func drawn(_ direction: VitalRateLine.Direction, _ words: String) -> String {
        direction.arrow + "\u{A0}" + words
    }
}

/// The line for the places that do not show, "11 more services in Agents" (A3): where there is a window to open, a
/// button that is a word and not a box, as the frame draws it, as high as the least click target; otherwise the words
/// alone.
struct GlanceMorePlaces: View {
    let words: String
    let openAgents: (@MainActor () -> Void)?

    var body: some View {
        if let openAgents {
            Button(action: openAgents) {
                text
                    .underline()
                    .frame(minHeight: SightSize.sizeHit)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frameProbe("places.more")
        } else {
            text
                .frame(minHeight: SightSize.sizeRowCompact)
        }
    }

    private var text: some View {
        Text(verbatim: words)
            .sightType(.caption)
            .foregroundStyle(SightColor.ink2)
            .agentsWrapped()
            .frameProbe("places.more.words")
    }
}
