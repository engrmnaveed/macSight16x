// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// The disk dropdown (A7d): the startup volume's free space and size; the drives' read and write rates over the span;
/// each volume with its free space and a bar of how much of it is used; the two rates now; the top users by disk.
///
/// A volume's bar is its used share, worked out from the free figure its line shows; a volume whose space is not known
/// has no bar and says why. The frame's health row is left out, since no source gives it (decision #40 d), and so is
/// its range switch, since the chart shows the last hour (decision #40 b). A row of top users draws no bar: a process's
/// disk counters are not what the Mac's disk activity counts, so one is not a share of the other (views.md §6.5).
public struct DiskDropdownView: View {
    private let model: DiskDropdown
    private let onBack: (@MainActor () -> Void)?
    private let onOpenSystem: (@MainActor () -> Void)?
    @State private var open: Set<ProcessList.RowID>

    @Environment(\.sightFormatter) private var formatter

    /// Makes the dropdown.
    ///
    /// - Parameters:
    ///   - model: What it shows.
    ///   - open: The top users' rows open at first.
    ///   - onBack: Returns to Glance, when the dropdown took Glance's place. Without it there is no back button.
    ///   - onOpenSystem: Opens the System section (M1-13). Without it there is no footer.
    public init(
        _ model: DiskDropdown,
        open: Set<ProcessList.RowID> = [],
        onBack: (@MainActor () -> Void)? = nil,
        onOpenSystem: (@MainActor () -> Void)? = nil
    ) {
        self.model = model
        _open = State(initialValue: open)
        self.onBack = onBack
        self.onOpenSystem = onOpenSystem
    }

    public var body: some View {
        DropdownScaffold(
            title: DiskDropdownText.disk,
            detail: model.detail(formatter),
            readout: model.headerReadout(formatter),
            onBack: onBack,
            onOpenSystem: onOpenSystem
        ) {
            VStack(spacing: 0) {
                VitalChart(
                    name: DiskDropdownText.disk,
                    series: [
                        ChartSeries(label: DiskDropdownText.read, metric: model.read, line: .solid),
                        ChartSeries(label: DiskDropdownText.write, metric: model.write, line: .dashed),
                    ],
                    window: model.window,
                    span: model.span
                )
                .frameProbe("chart")
                HairlineDivider()
                VStack(spacing: 0) {
                    volumes
                        .frameProbe("volumes")
                    rates
                        .frameProbe("rates")
                }
                .background(SightColor.surface1)
                .frameProbe("breakdown")
                HairlineDivider()
                TopUsersSection(
                    list: model.topUsers,
                    detail: DropdownText.detail(of: .disk),
                    whole: nil,
                    open: $open
                )
                .frameProbe("topUsers")
            }
        }
    }

    // MARK: Volumes

    /// The volumes, a line between each; or, while there are none to show, one row that says why.
    @ViewBuilder
    private var volumes: some View {
        switch model.volumes {
        case let .known(list):
            VStack(spacing: 0) {
                ForEach(list.indices, id: \.self) { index in
                    if index > 0 {
                        HairlineDivider()
                    }
                    DiskVolumeRow(volume: list[index], window: model.window, index: index)
                        .frameProbe("volume.\(index)")
                }
            }
        case let .unknown(reason):
            VStack(spacing: 0) {
                Group {
                    switch reason {
                    case .notReported:
                        PlaceholderBlock()
                    case .notCovered:
                        Text(verbatim: VitalsText.unavailableShown)
                            .sightType(.caption)
                            .foregroundStyle(SightColor.ink3)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, SightSpacing.space3)
                .frame(minHeight: SightSize.sizeRowCompact)
                .accessibilityElement(children: .ignore)
                .spoken(DiskDropdownSpoken.volumesState(reason))
            }
        }
    }

    // MARK: Rates

    /// Read and write now, each beside its legend key, in a row of the breakdown (A7d: the frame's `.tr`).
    private var rates: some View {
        HStack(spacing: SightSpacing.space3) {
            rate(DiskDropdownText.read, .solid, model.read)
            rate(DiskDropdownText.write, .dashed, model.write)
        }
        .modifier(BreakdownRow())
    }

    /// One half of the row: a legend key, then the rate in `data`.
    private func rate(_ label: String, _ line: ChartLine, _ metric: VitalMetric) -> some View {
        let readout = model.rateReadout(metric, formatter)
        return HStack(spacing: SightSpacing.space1) {
            ChartKey(label: label, line: line)
            Spacer(minLength: 0)
            ReadoutText(readout: readout, style: .data)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .spoken(DiskDropdownSpoken.rate(label, readout))
    }
}

/// One volume: its name, "external" when it is not inside the Mac, its free space beside its size, and a bar of the
/// share that is used (A7d: `.tr` with a `.hbar.tall`). Where the space is not known, its state stands in the line's
/// place and there is no bar. One VoiceOver element, which says what is drawn.
private struct DiskVolumeRow: View {
    let volume: DiskDropdown.Volume
    let window: DateInterval
    let index: Int

    @Environment(\.sightFormatter) private var formatter

    var body: some View {
        let space = volume.space(window: window, formatter: formatter)
        VStack(spacing: SightSpacing.space1) {
            HStack(alignment: .firstTextBaseline, spacing: SightSpacing.space3) {
                HStack(alignment: .firstTextBaseline, spacing: SightSpacing.space1) {
                    name
                        .sightType(.bodyStrong)
                        .foregroundStyle(SightColor.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frameProbe("volume.\(index).name")
                    if volume.isExternal {
                        Text(verbatim: DiskDropdownText.external)
                            .sightType(.caption)
                            .foregroundStyle(SightColor.ink3)
                            .lineLimit(1)
                            .fixedSize()
                            .frameProbe("volume.\(index).external")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                line(space)
                    .layoutPriority(1)
                    .frameProbe("volume.\(index).line")
            }
            if let used = space.usedShare {
                ShareBar(
                    parts: [ShareBar.Part(share: used, fill: .neutral)],
                    height: DropdownLayout.tallBarHeight
                )
                .frameProbe("volume.\(index).bar")
            }
        }
        .padding(.vertical, SightSpacing.space2)
        .padding(.horizontal, SightSpacing.space3)
        .accessibilityElement(children: .ignore)
        .spoken(DiskDropdownSpoken.volume(volume, window: window, formatter: formatter))
    }

    /// The name as plain text, or the words for one with nothing readable left.
    @ViewBuilder
    private var name: some View {
        switch volume.name {
        case let .known(text): ObservedText(text)
        case .unknown: Text(verbatim: ObservedText.unreadable)
        }
    }

    /// "412 GB free of 994 GB" in `caption`, `ink-2`; or the state that stands in its place.
    @ViewBuilder
    private func line(_ space: DiskVolumeSpace) -> some View {
        if let line = space.line {
            Text(verbatim: line.shown)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink2)
                .lineLimit(1)
                .fixedSize()
        } else if let state = space.state {
            ReadoutText(readout: state, style: .caption)
        }
    }
}
