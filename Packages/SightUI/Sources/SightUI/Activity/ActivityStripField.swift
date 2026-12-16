// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// A field of the detail strip: which it is, its title, and its value as VoiceOver reads it and its help tag says it,
/// the plain reading.
struct ActivityStripField: Hashable {
    /// Which field it is, in B4's order, with Account, which B4 does not draw, after Who.
    enum Kind: Hashable, CaseIterable {
        case who
        case account
        case tool
        case host
        case port
        case firstSeen
        case sent
        case received
        case verdict
    }

    let kind: Kind
    let title: String
    let spoken: String

    /// The field's help tag: the Host's whole plain reading, since the Host alone is cut (at its head); none for any
    /// other field, which wraps and is never cut, so that VoiceOver hears no value twice (the lead's ruling F6).
    var help: String? {
        kind == .host ? spoken : nil
    }

    /// A row's fields in B4's order (views.md §13.11, §13.12): Who, Account, Tool, Host, Port, First seen, Sent,
    /// Received and Verdict, each with its value's plain reading. A field with no value is left out, never shown empty:
    /// an Account that is the person's own, a Tool or a Host the row has none of, a Port that is not known, and for an
    /// event that is not a connection everything but Who, which has no First seen, no amounts and no verdict to say.
    static func fields(_ row: ActivityTableRow) -> [ActivityStripField] {
        let detail = row.detail
        let who = ActivityStripField(kind: .who, title: ActivityText.fieldWho, spoken: detail.who.spoken)
        guard row.isConnection else { return [who] }
        let all: [ActivityStripField?] = [
            who,
            detail.account.map {
                ActivityStripField(kind: .account, title: ActivityText.fieldAccount, spoken: $0.spoken)
            },
            detail.tool.map { ActivityStripField(kind: .tool, title: ActivityText.fieldTool, spoken: $0.spoken) },
            detail.host.map { ActivityStripField(kind: .host, title: ActivityText.fieldHost, spoken: $0.spoken) },
            detail.port.map { ActivityStripField(kind: .port, title: ActivityText.fieldPort, spoken: $0) },
            detail.firstSeen.map {
                ActivityStripField(kind: .firstSeen, title: ActivityText.fieldFirstSeen, spoken: $0)
            },
            ActivityStripField(kind: .sent, title: ActivityText.columnSent, spoken: row.sent.text),
            ActivityStripField(kind: .received, title: ActivityText.columnReceived, spoken: row.received.text),
            ActivityStripField(kind: .verdict, title: ActivityText.columnVerdict, spoken: row.verdictText),
        ]
        return all.compactMap(\.self)
    }
}

/// The strip's fields in rows of `ActivityLayout.stripColumns` columns of one width, `space-6` apart, the rows
/// `space-2` apart, each as high as its tallest field (B4: `grid-template-columns: repeat(4, minmax(0, 1fr))`,
/// `gap: 8px 24px`).
struct ActivityStripGrid: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        let heights = rowHeights(subviews, column: ActivityLayout.stripColumn(width: width))
        let gaps = CGFloat(max(0, heights.count - 1)) * SightSpacing.space2
        return CGSize(width: width, height: heights.reduce(0, +) + gaps)
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        let column = ActivityLayout.stripColumn(width: bounds.width)
        let heights = rowHeights(subviews, column: column)
        var top = bounds.minY
        for (index, subview) in subviews.enumerated() {
            let (line, place) = index.quotientAndRemainder(dividingBy: ActivityLayout.stripColumns)
            if place == 0, line > 0 {
                top += heights[line - 1] + SightSpacing.space2
            }
            subview.place(
                at: CGPoint(x: bounds.minX + CGFloat(place) * (column + SightSpacing.space6), y: top),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: column, height: nil)
            )
        }
    }

    /// Each row's height: its tallest field at the column's width.
    private func rowHeights(_ subviews: Subviews, column: CGFloat) -> [CGFloat] {
        stride(from: 0, to: subviews.count, by: ActivityLayout.stripColumns).map { start in
            subviews[start ..< min(start + ActivityLayout.stripColumns, subviews.count)].map {
                $0.sizeThatFits(ProposedViewSize(width: column, height: nil)).height
            }.max() ?? 0
        }
    }
}
