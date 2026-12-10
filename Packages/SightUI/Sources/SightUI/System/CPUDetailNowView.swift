// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// The CPU detail's first block (B17: "CPU now"): usage as the big number with "of 12 cores" beside it, and under it
/// User, System, Load average and Uptime, each a label in a 96 pt column and its value. It is not a card: it stands on
/// the page, as the frame draws it.
///
/// The chip's name, which the frame has as the last row, is left out (decision #40 d): no documented interface gives
/// it. The load averages are in `data`, as the frame sets them; the uptime is a duration in `body`; a state without a
/// value keeps the value's place (copy guide §5).
struct CPUDetailNowView: View {
    let model: CPUDetailModel

    var body: some View {
        VStack(alignment: .leading, spacing: CPUDetailLayout.nowGap) {
            headline
            rows
        }
        // 256 wide as the frame has it, and wider only for a figure that needs more (a load average of three digits).
        .fixedSize(horizontal: true, vertical: false)
        .frame(minWidth: CPUDetailLayout.nowWidth, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .frameProbe("now")
    }

    // MARK: The big number

    /// The usage, and the number of cores it is a share of, as one heading: "CPU", "23%, 12 cores". Skeleton while
    /// the source has not answered (F7, loading), at the number's own line.
    private var headline: some View {
        Group {
            if model.state == .loading {
                SystemSkeleton(
                    width: CPUDetailLayout.skeletonValue.width,
                    height: CPUDetailLayout.skeletonValue.height
                )
                .frameProbe("now.value")
            } else {
                HStack(alignment: .firstTextBaseline, spacing: CPUDetailLayout.headlineGap) {
                    SystemStatValue(readout: model.now.usage, style: .statXl)
                        .frameProbe("now.value")
                    if let ofCores = model.now.ofCores {
                        Text(verbatim: ofCores)
                            .sightType(.caption)
                            .foregroundStyle(SightColor.ink2)
                            .lineLimit(1)
                            .fixedSize()
                            .frameProbe("now.cores")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: TypeStyle.statXl.lineHeight, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .spoken(model.now.heading)
        .accessibilityAddTraits(.isHeader)
        .helpTag(model.now.help)
        .frameProbe("now.headline")
    }

    // MARK: The rows

    private var rows: some View {
        let now = model.now
        return Grid(
            alignment: .leadingFirstTextBaseline,
            horizontalSpacing: CPUDetailLayout.keyGap,
            verticalSpacing: CPUDetailLayout.rowGap
        ) {
            GridRow {
                key(DropdownText.user)
                ReadoutText(readout: now.user, style: .data)
                    .frameProbe("now.user")
                    .rowValue()
                    .spoken(now.userSpoken)
            }
            GridRow {
                key(DropdownText.system)
                ReadoutText(readout: now.system, style: .data)
                    .frameProbe("now.system")
                    .rowValue()
                    .spoken(now.systemSpoken)
            }
            GridRow {
                key(DropdownText.loadAverage)
                loadAverages(now)
            }
            GridRow {
                key(DropdownText.uptime)
                ReadoutText(readout: now.uptime, style: .body)
                    .frameProbe("now.uptime")
                    .rowValue()
                    .spoken(now.uptimeSpoken)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frameProbe("now.rows")
    }

    /// A row's label in `caption`, `ink-3`, in its 96 pt column (B17: `.kv > .k`). It is read with the value, as one
    /// element, so it is not read on its own as well.
    private func key(_ text: String) -> some View {
        Text(verbatim: text)
            .sightType(.caption)
            .foregroundStyle(SightColor.ink3)
            .lineLimit(1)
            .frame(width: CPUDetailLayout.keyColumn, alignment: .leading)
            .frame(minHeight: CPUDetailLayout.rowHeight)
            .accessibilityHidden(true)
    }

    /// The load averages over 1, 5 and 15 minutes, with dots between them, in `ink` (the frame sets the three values
    /// and the dots as one run of text); three of the same state without a value say it once.
    private func loadAverages(_ now: CPUDetailModel.Now) -> some View {
        HStack(spacing: 0) {
            ForEach(now.loads.indices, id: \.self) { index in
                if index > 0 {
                    Text(verbatim: " \u{00B7} ")
                        .sightType(.data)
                        .foregroundStyle(SightColor.ink)
                }
                ReadoutText(readout: now.loads[index], style: .data)
            }
        }
        .frameProbe("now.load")
        .rowValue()
        .spoken(now.loadSpoken)
    }
}

private extension View {
    /// A row's value as one element for VoiceOver, at the row's height whatever stands in the value's place.
    func rowValue() -> some View {
        frame(minHeight: CPUDetailLayout.rowHeight, alignment: .leading)
            .accessibilityElement(children: .ignore)
    }
}
