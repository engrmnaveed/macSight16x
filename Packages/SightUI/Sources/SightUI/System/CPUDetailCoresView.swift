// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// The CPU detail's per-core bars (B17: "Per-core use"): a card with one bar for each core in the kernel's order, each
/// a 20 × 44 well in `surface-3` filled from the bottom in `ink-3` to the core's share, and the core's number under
/// it in `micro`.
///
/// The frame groups the cores into performance and efficiency cores with an average for each; no documented interface
/// says which core is which (decision #40 d), so there is one group under "Cores", as in the CPU dropdown (A7a). A
/// core with no reading now has a dashed outline in the well's place, as an unavailable panel has where its chart
/// would be (F7): an empty well would read as a core at zero. With more cores than fit, the bars and the gaps shrink
/// together (`CPUDetailLayout.coreBars`). Nothing animates: the frame's 200 ms ease on each bar is left out.
struct CPUDetailCoresView: View {
    let model: CPUDetailModel

    @Environment(\.sightFormatter) private var formatter

    var body: some View {
        VStack(alignment: .leading, spacing: CPUDetailLayout.coresGap) {
            Text(verbatim: DropdownText.cores)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink3)
                .accessibilityHidden(true)
            area
        }
        .padding(.vertical, CPUDetailLayout.cardPaddingDown)
        .padding(.horizontal, CPUDetailLayout.cardPaddingAcross)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .systemCard()
        .accessibilityElement(children: .contain)
        .frameProbe("cores")
    }

    /// The bars, or what stands in their place: a block at their size while the source has not answered, the cause
    /// where it cannot be read.
    @ViewBuilder
    private var area: some View {
        switch model.state {
        case .loading:
            SystemSkeleton(height: CPUDetailLayout.coresAreaHeight)
                .frameProbe("cores.area")
                .accessibilityElement(children: .ignore)
                .spoken(model.cores.spoken)
        case .unavailable:
            if let note = model.unavailableNote {
                SystemUnavailableNote(text: note, height: CPUDetailLayout.coresAreaHeight)
                    .frameProbe("cores.area")
            }
        case .normal:
            if model.cores.values.isEmpty {
                // Cores that the source has not given yet: a block at the bars' size, never an empty well.
                SystemSkeleton(height: CPUDetailLayout.coresAreaHeight)
                    .frameProbe("cores.area")
                    .accessibilityElement(children: .ignore)
                    .spoken(model.cores.spoken)
            } else {
                bars(model.cores.values)
            }
        }
    }

    private func bars(_ values: [Double?]) -> some View {
        GeometryReader { proxy in
            let layout = CPUDetailLayout.coreBars(count: values.count, room: proxy.size.width)
            HStack(alignment: .top, spacing: layout.gap) {
                ForEach(values.indices, id: \.self) { index in
                    VStack(spacing: CPUDetailLayout.coreLabelGap) {
                        bar(values[index], width: layout.width)
                            .frameProbe("cores.bar.\(index)")
                        if layout.showsNumbers {
                            Text(verbatim: formatter.count(index + 1))
                                .sightType(.micro)
                                .foregroundStyle(SightColor.ink3)
                                .lineLimit(1)
                                .fixedSize()
                                .frame(width: layout.width)
                                .frameProbe("cores.number.\(index)")
                        }
                    }
                }
            }
        }
        .frame(height: CPUDetailLayout.coresAreaHeight)
        .frameProbe("cores.area")
        .accessibilityElement(children: .ignore)
        .spoken(model.cores.spoken)
    }

    /// A core's well and its fill, or the dashed outline of a core with no reading.
    @ViewBuilder
    private func bar(_ value: Double?, width: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: CPUDetailLayout.coreRadius, style: .continuous)
        if let value {
            ZStack(alignment: .bottom) {
                Rectangle().fill(SightColor.surface3)
                Rectangle()
                    .fill(SightColor.ink3)
                    .frame(height: CGFloat(value) * CPUDetailLayout.coreBarHeight)
            }
            .frame(width: width, height: CPUDetailLayout.coreBarHeight)
            .clipShape(shape)
        } else {
            shape
                .strokeBorder(
                    SightColor.lineStrong,
                    style: StrokeStyle(lineWidth: HairlineDivider.width, dash: SystemLayout.noteDash)
                )
                .frame(width: width, height: CPUDetailLayout.coreBarHeight)
        }
    }
}
