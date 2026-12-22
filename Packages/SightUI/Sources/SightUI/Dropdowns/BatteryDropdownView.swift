// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// The battery dropdown (A7e): the charge now, the state in words with its time where one is valid, the charge over
/// the last hour, the time left or until full, the maximum capacity and the condition where the battery publishes
/// them, and the top users by power.
///
/// The chart runs from 0 to 100 percent whatever the data (views.md §2). A row of the breakdown is drawn only where
/// there is something to say: the time only in the state it belongs to, the maximum capacity and the condition only
/// where the battery publishes them; when there is no row, the breakdown and its line are left out. The top users have
/// no bar, since there is no whole for a process's power to be a share of, and no "Not in this list" (decision #33).
/// Nothing draws cycles, power draw, voltage or Bluetooth devices: they are left out by ruling (views.md §6.9).
///
/// Glance gives it a new model each second. As in the other dropdowns, each part is built again only when what it
/// shows changes (views.md §6.10): the header and the rows when their words do.
public struct BatteryDropdownView: View {
    private let model: BatteryDropdown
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
        _ model: BatteryDropdown,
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
        let rows = model.rows(formatter)
        return DropdownScaffold(
            title: VitalsText.battery,
            detail: model.detail(formatter),
            readout: model.chargeReadout(formatter),
            onBack: onBack,
            onOpenSystem: onOpenSystem
        ) {
            VStack(spacing: 0) {
                VitalChart(
                    name: VitalsText.battery,
                    series: [ChartSeries(label: BatteryDropdownText.charge, metric: model.charge, line: .neutral)],
                    window: model.window,
                    span: model.span
                )
                .frameProbe("chart")
                // Under a line of their own; no line either where the battery has nothing to say there.
                if !rows.isEmpty {
                    HairlineDivider()
                    BatteryRows(rows: rows)
                        .equatable()
                        .frameProbe("breakdown")
                }
                HairlineDivider()
                TopUsersSection(
                    list: model.topUsers,
                    detail: DropdownText.detail(of: .power),
                    whole: nil,
                    open: $open
                )
                .equatable()
                .frameProbe("topUsers")
            }
        }
    }
}

/// The rows under the battery's chart, one fact in each: the time the state has, the maximum capacity, the condition.
private struct BatteryRows: View, Equatable {
    let rows: [BatteryDropdown.Row]

    @Environment(\.dropdownBuilds) private var builds

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.rows == rhs.rows
    }

    var body: some View {
        builds?.count(.batteryRows)
        return VStack(spacing: 0) {
            ForEach(rows.indices, id: \.self) { index in
                let row = rows[index]
                line(row)
                    .padding(.horizontal, SightSpacing.space3)
                    .frame(minHeight: SightSize.sizeRowCompact)
                    // The divider above the first row is the region's; each row after it has its own (A7: `.tr`).
                    .overlay(alignment: .top) {
                        if index > 0 {
                            HairlineDivider()
                        }
                    }
                    .frameProbe("breakdown.\(index)")
            }
        }
        .background(SightColor.surface1)
    }

    /// The style a row's value is drawn in: the time and the capacity are numbers, in `data`; the condition is a word,
    /// in `bodyStrong`, as memory's pressure word is (A7b).
    private static func style(of kind: BatteryDropdown.RowKind) -> TypeStyle {
        switch kind {
        case .time, .maximumCapacity: .data
        case .condition: .bodyStrong
        }
    }

    /// One row: its label in `caption`, `ink-2`, and its value at the right edge, or a word or a block where the value
    /// is not there. One element for VoiceOver.
    private func line(_ row: BatteryDropdown.Row) -> some View {
        HStack(spacing: SightSpacing.space3) {
            Text(verbatim: row.label)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink2)
                .lineLimit(1)
                .frameProbe("breakdown.\(row.kind).label")
            Spacer(minLength: 0)
            ReadoutText(readout: row.readout, style: Self.style(of: row.kind))
                .frameProbe("breakdown.\(row.kind).value")
        }
        .accessibilityElement(children: .ignore)
        .spoken(BatteryDropdownSpoken.row(row))
        .helpTag(row.readout.help)
    }
}
