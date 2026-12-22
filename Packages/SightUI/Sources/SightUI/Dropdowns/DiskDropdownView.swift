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
///
/// Glance gives it a new model each second. As in the other dropdowns, each part is built again only when what it
/// shows changes (views.md §6.10): a volume's row when its space does, though the window it is read at moves.
public struct DiskDropdownView: View {
    private let model: DiskDropdown
    private let onBack: (@MainActor () -> Void)?
    private let onOpenSystem: (@MainActor () -> Void)?
    @State private var open: Set<ProcessList.RowID>

    @Environment(\.sightFormatter) private var formatter
    @Environment(\.dropdownBuilds) private var builds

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
        builds?.count(.dropdown)
        return DropdownScaffold(
            title: DiskDropdownText.disk,
            detail: model.detail(formatter),
            readout: model.headerReadout(formatter),
            onBack: onBack,
            onOpenSystem: onOpenSystem
        ) {
            VStack(spacing: 0) {
                VitalChart(
                    name: DiskDropdownText.disk,
                    series: model.chartSeries,
                    window: model.window,
                    span: model.span
                )
                .frameProbe("chart")
                HairlineDivider()
                VStack(spacing: 0) {
                    volumes
                        .frameProbe("volumes")
                    DiskRatesRow(rows: model.rateRows(formatter))
                        .equatable()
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
                .equatable()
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
                    DiskVolumeRow(volume: list[index], window: model.window, formatter: formatter, index: index)
                        .equatable()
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
}

/// Read and write now, each beside its legend key, in a row of the breakdown (A7d: the frame's `.tr`).
private struct DiskRatesRow: View, Equatable {
    let rows: [DiskRateRow]

    @Environment(\.dropdownBuilds) private var builds

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.rows == rhs.rows
    }

    var body: some View {
        builds?.count(.rates)
        return HStack(spacing: SightSpacing.space3) {
            ForEach(rows.indices, id: \.self) { index in
                rate(rows[index], index: index)
            }
        }
        .modifier(BreakdownRow())
    }

    /// One half of the row: a legend key, then the rate in `data`. A rate that is unavailable for a cause carries it
    /// as its help tag.
    private func rate(_ row: DiskRateRow, index: Int) -> some View {
        HStack(spacing: SightSpacing.space1) {
            ChartKey(label: row.label, line: row.line)
            Spacer(minLength: 0)
            ReadoutText(readout: row.readout, style: .data)
                .frameProbe("rate.\(index).value")
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .spoken(DiskDropdownSpoken.rate(row.label, row.readout))
        .helpTag(row.readout.help)
    }
}

/// One volume: its name, "external" when it is not inside the Mac, its free space beside its size, and a bar of the
/// share that is used (A7d: `.tr` with a `.hbar.tall`). Where the space is not known, its state stands in the line's
/// place and there is no bar. One VoiceOver element, which says what is drawn.
///
/// It holds what the volume shows at the end of the window and not the volume or the window, which change with every
/// model, so two rows that draw and read the same are equal.
private struct DiskVolumeRow: View, Equatable {
    let name: Observed<ObservedString>
    let isExternal: Bool
    let space: DiskVolumeSpace
    let spoken: SpokenElement
    let index: Int

    @Environment(\.dropdownBuilds) private var builds

    init(volume: DiskDropdown.Volume, window: DateInterval, formatter: SightFormatter, index: Int) {
        name = volume.name
        isExternal = volume.isExternal
        space = volume.space(window: window, formatter: formatter)
        spoken = DiskDropdownSpoken.volume(volume, window: window, formatter: formatter)
        self.index = index
    }

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.name == rhs.name && lhs.isExternal == rhs.isExternal && lhs.space == rhs.space
            && lhs.spoken == rhs.spoken && lhs.index == rhs.index
    }

    var body: some View {
        builds?.count(.volumes)
        return VStack(spacing: SightSpacing.space1) {
            HStack(alignment: .firstTextBaseline, spacing: SightSpacing.space3) {
                HStack(alignment: .firstTextBaseline, spacing: SightSpacing.space1) {
                    shownName
                        .sightType(.bodyStrong)
                        .foregroundStyle(SightColor.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frameProbe("volume.\(index).name")
                    if isExternal {
                        Text(verbatim: DiskDropdownText.external)
                            .sightType(.caption)
                            .foregroundStyle(SightColor.ink3)
                            .lineLimit(1)
                            .fixedSize()
                            .frameProbe("volume.\(index).external")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                line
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
        .spoken(spoken)
        .helpTag(space.help)
    }

    /// The name as plain text, or the words for one with nothing readable left.
    @ViewBuilder
    private var shownName: some View {
        switch name {
        case let .known(text): ObservedText(text)
        case .unknown: Text(verbatim: ObservedText.unreadable)
        }
    }

    /// "412 GB free of 994 GB" in `caption`, `ink-2`; or the state that stands in its place.
    @ViewBuilder
    private var line: some View {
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
