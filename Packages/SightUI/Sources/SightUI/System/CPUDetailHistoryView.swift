// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// The CPU detail's history chart (B17: "CPU history"): a card with the range's title, a key for each line and the peak
/// named at its right; a 96 pt chart of user time (solid) and system time (dashed) on a fixed 0 to 100 percent scale
/// with a line across the middle; its 100%, 50% and 0 beside it; and five time labels under it, the last "now".
///
/// Our own drawing (`SystemChart`), so its lines break at a gap, a record that begins late shows nothing to its left,
/// and an unknown is a gap, never a zero. Under the time labels, only when there is something to say: where the record
/// begins, what a break in a line is, and that nothing has been recorded yet. The two lines are not stacked: the frame
/// draws them on one scale, the system line the lower. VoiceOver reads the chart as one element (`SystemSpoken.chart`).
struct CPUDetailHistoryView: View {
    let model: CPUDetailModel

    @Environment(\.sightFormatter) private var formatter

    var body: some View {
        VStack(alignment: .leading, spacing: CPUDetailLayout.historyGap) {
            header
            switch model.state {
            case .loading:
                SystemSkeleton(height: CPUDetailLayout.chartAreaHeight)
                    .frameProbe("history.chart")
            case .unavailable:
                if let note = model.unavailableNote {
                    SystemUnavailableNote(text: note, height: CPUDetailLayout.chartAreaHeight)
                        .frameProbe("history.chart")
                }
            case .normal:
                chartRow
                timeLabels
            }
            footnotes
        }
        .padding(.vertical, CPUDetailLayout.cardPaddingDown)
        .padding(.horizontal, CPUDetailLayout.cardPaddingAcross)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .systemCard()
        .accessibilityElement(children: .contain)
        .frameProbe("history")
    }

    // MARK: Header

    /// The title, the keys and the peak (B17: `h2.lbl`, two `.key`s, and a caption at the right). The label is in
    /// `caption`, `ink-3`, the nearest token to `.lbl` (11/14 semibold), as the panels' are.
    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: CPUDetailLayout.headerGap) {
            Text(verbatim: model.history.title)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink3)
                .lineLimit(1)
                .fixedSize()
                .accessibilityAddTraits(.isHeader)
                .frameProbe("history.title")
            ForEach(model.history.keys.indices, id: \.self) { index in
                SystemKeyView(key: model.history.keys[index])
                    .frameProbe("history.key.\(index)")
            }
            Spacer(minLength: CPUDetailLayout.headerGap)
            if let peak = model.history.peak {
                Text(verbatim: peak)
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink3)
                    .lineLimit(1)
                    .fixedSize()
                    .frameProbe("history.peak")
            }
        }
        .frameProbe("history.header")
    }

    // MARK: Chart

    /// The chart and, at its right, the scale's three labels.
    private var chartRow: some View {
        HStack(alignment: .top, spacing: CPUDetailLayout.axisGap) {
            SystemChart(
                lines: model.history.lines,
                window: model.window,
                scale: .fraction,
                keys: [],
                spoken: model.history.spoken,
                audio: model.history.audio,
                probe: "history",
                height: CPUDetailLayout.chartHeight,
                showsMiddleLine: true
            )
            .frameProbe("history.chart")
            valueLabels
        }
    }

    /// 100%, 50% and 0, from the top of the chart to its bottom (B17: `.t-micro`, space between). Hidden from
    /// VoiceOver: the chart says its values.
    private var valueLabels: some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(verbatim: formatter.percent(fraction: 1))
            Spacer(minLength: 0)
            Text(verbatim: formatter.percent(fraction: 0.5))
            Spacer(minLength: 0)
            Text(verbatim: formatter.count(0))
        }
        .sightType(.micro)
        .foregroundStyle(SightColor.ink3)
        .frame(width: CPUDetailLayout.axisWidth, height: CPUDetailLayout.chartHeight, alignment: .trailing)
        .accessibilityHidden(true)
        .frameProbe("history.values")
    }

    /// The five time labels under the chart, each where its time falls across it: the first starts at the chart's left
    /// edge and the last, "now", ends at its right edge. Hidden from VoiceOver: the chart says its times.
    private var timeLabels: some View {
        HStack(spacing: CPUDetailLayout.axisGap) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    ForEach(Array(model.history.axis.enumerated()), id: \.offset) { index, label in
                        Text(verbatim: label.text)
                            .sightType(.micro)
                            .foregroundStyle(SightColor.ink3)
                            .lineLimit(1)
                            .fixedSize()
                            .frameProbe("history.time.\(index)")
                            // A frame of no width puts the text where its alignment says: starting at the point,
                            // centered
                            // on it, or ending at it.
                            .frame(width: 0, alignment: alignment(of: index, in: model.history.axis.count))
                            .offset(x: CGFloat(label.position) * proxy.size.width)
                    }
                }
            }
            .frame(height: CPUDetailLayout.timeLabelsHeight)
            Color.clear.frame(width: CPUDetailLayout.axisWidth, height: CPUDetailLayout.timeLabelsHeight)
        }
        .accessibilityHidden(true)
        .frameProbe("history.times")
    }

    private func alignment(of index: Int, in count: Int) -> Alignment {
        switch index {
        case 0: .leading
        case count - 1: .trailing
        default: .center
        }
    }

    // MARK: Under the chart

    /// What the chart says about history it cannot draw, and that nothing has been recorded yet: each only when there
    /// is something to say.
    @ViewBuilder
    private var footnotes: some View {
        let history = model.history
        if history.caption != nil || history.hasBreaks || model.isCollecting {
            VStack(alignment: .leading, spacing: SightSpacing.space1) {
                if model.isCollecting {
                    Text(verbatim: SystemText.collecting)
                        .sightType(.body)
                        .foregroundStyle(SightColor.ink)
                        .frameProbe("history.collecting")
                }
                if let caption = history.caption {
                    Text(verbatim: caption)
                        .sightType(.caption)
                        .foregroundStyle(SightColor.ink3)
                        .frameProbe("history.caption")
                }
                if history.hasBreaks {
                    Text(verbatim: ChartNote.breakExplanation)
                        .sightType(.caption)
                        .foregroundStyle(SightColor.ink3)
                        .frameProbe("history.breakExplanation")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
