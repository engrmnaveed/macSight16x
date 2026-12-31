// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// System's table of the apps that use the most right now (B16, from 4×): the top five by CPU, with their processes,
/// CPU, memory and power, and how many more apps there are as plain text. An app opens to its largest processes; from
/// 16× a process row also says its pid.
///
/// Custom rows, as the dropdowns' lists are: five rows do not need a native table, which belongs to M2-15's long
/// lists. Which rows are open is held by the overview. Names are untrusted and shown only through the display
/// functions. The frame's network column is left out (no source gives bytes per app) and "energy impact" reads
/// "Power", in watts (decision #58).
///
/// The CPU detail (B17) draws the same table with the columns its frame has: no memory, and a bar beside CPU that is a
/// share of the CPU in use (`SystemTableModel.Kind`).
struct SystemTableView: View {
    let model: SystemTableModel
    let depth: Depth
    @Binding var open: Set<ProcessList.RowID>

    private var showsMemory: Bool {
        model.kind.showsMemory
    }

    private var showsBar: Bool {
        model.kind.showsBar
    }

    var body: some View {
        VStack(spacing: 0) {
            titleRow
            columnHeaders
            switch model.body {
            case let .rows(rows):
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    appRow(row, index: index)
                    if open.contains(row.id) {
                        ForEach(row.members) { processRow($0) }
                        if let more = row.more {
                            moreRow(more)
                        }
                    }
                }
                if let coverage = model.coverage {
                    coverageRow(coverage)
                }
            case .notRead:
                VStack(spacing: 0) {
                    ForEach(Array([0.5, 0.4, 0.45, 0.35, 0.4].enumerated()), id: \.offset) { _, share in
                        SystemSkeletonShare(share: share)
                            .padding(.horizontal, SystemLayout.panelPaddingAcross)
                            .frame(minHeight: SystemLayout.rowHeight)
                            .topHairline()
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(SystemText.topUsersTitle)
                .accessibilityValue(VitalsText.notReadYetSpoken)
            case .unavailable:
                Text(verbatim: VitalsText.unavailableShown)
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink3)
                    .padding(.horizontal, SystemLayout.panelPaddingAcross)
                    .frame(maxWidth: .infinity, minHeight: SystemLayout.rowHeight, alignment: .leading)
                    .topHairline()
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(SystemText.topUsersTitle)
                    .accessibilityValue(VitalsText.unavailableSpoken(nil))
            }
        }
        // As tall as its row when it shares one with a panel, as a grid item is (B16: `align-items: stretch`).
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .systemCard()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(SystemText.topUsersTitle)
        .frameProbe("table")
    }

    // MARK: Title and headers

    /// The title with "33 more apps" at its right, which is text and not a link until M2-15.
    private var titleRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: SystemLayout.columnGap) {
            Text(verbatim: SystemText.topUsersTitle)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink3)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: SightSpacing.space2)
            if let more = model.moreApps {
                Text(verbatim: more)
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink3)
                    .frameProbe("table.more")
            }
        }
        .lineLimit(1)
        .padding(.horizontal, SystemLayout.panelPaddingAcross)
        .padding(.top, SystemLayout.titleRowPadding.top)
        .padding(.bottom, SystemLayout.titleRowPadding.bottom)
        .frameProbe("table.title")
    }

    private var columnHeaders: some View {
        HStack(spacing: SystemLayout.columnGap) {
            Color.clear.frame(width: SystemLayout.glyphSize)
            header(SystemText.appColumn).frame(maxWidth: .infinity, alignment: .leading)
            header(SystemText.processesColumn).frame(width: SystemLayout.processesColumn, alignment: .trailing)
                .frameProbe("table.header.processes")
            if showsBar {
                Color.clear.frame(width: SystemLayout.barColumn)
            }
            header(SystemText.cpuColumn).frame(width: SystemLayout.cpuColumn, alignment: .trailing)
                .frameProbe("table.header.cpu")
            if showsMemory {
                header(SystemText.memoryColumn).frame(width: SystemLayout.memoryColumn, alignment: .trailing)
                    .frameProbe("table.header.memory")
            }
            header(SystemText.power).frame(width: SystemLayout.powerColumn, alignment: .trailing)
                .frameProbe("table.header.power")
            Color.clear.frame(width: SystemLayout.chevronColumn)
        }
        .padding(.horizontal, SystemLayout.panelPaddingAcross)
        .frame(height: SystemLayout.tableHeaderHeight)
        .background(SightColor.surface2)
        .accessibilityHidden(true)
        .frameProbe("table.header")
    }

    private func header(_ text: String) -> some View {
        Text(verbatim: text)
            .sightType(.caption)
            .foregroundStyle(SightColor.ink3)
            .lineLimit(1)
    }

    // MARK: Rows

    private func appRow(_ row: SystemTableModel.Row, index: Int) -> some View {
        let toggle = toggle(row)
        return HStack(spacing: SystemLayout.columnGap) {
            // The name and figures are one element for VoiceOver; the chevron is a button of its own.
            HStack(spacing: SystemLayout.columnGap) {
                HStack(spacing: SightSpacing.space2) {
                    ProcessGlyph(isApp: row.isApp)
                    Text(verbatim: row.name)
                        .sightType(.body)
                        .foregroundStyle(SightColor.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Group {
                    if let count = row.processCount {
                        Text(verbatim: count).sightType(.data).foregroundStyle(SightColor.ink)
                    }
                }
                .frame(width: SystemLayout.processesColumn, alignment: .trailing)
                if showsBar {
                    SystemTableBar(bar: row.bar)
                        .frameProbe("table.row.\(index).bar")
                }
                figure(row.cpu, width: SystemLayout.cpuColumn)
                if showsMemory {
                    figure(row.memory, width: SystemLayout.memoryColumn)
                }
                figure(row.power, width: SystemLayout.powerColumn)
            }
            .accessibilityElement(children: .ignore)
            .spoken(row.spoken)
            chevron(row, press: toggle)
        }
        .padding(.horizontal, SystemLayout.panelPaddingAcross)
        .frame(minHeight: SystemLayout.rowHeight)
        .rowClick("table.row.\(index)", shape: .band, press: toggle)
        .topHairline()
        .frameProbe("table.row.\(index)")
    }

    private func figure(_ readout: VitalReadout, width: CGFloat) -> some View {
        ReadoutText(readout: readout, style: .data)
            .frame(width: width, alignment: .trailing)
    }

    /// The row and its chevron share one action, or neither acts.
    private func toggle(_ row: SystemTableModel.Row) -> (@MainActor () -> Void)? {
        guard row.canOpen else { return nil }
        return {
            if open.contains(row.id) {
                open.remove(row.id)
            } else {
                open.insert(row.id)
            }
        }
    }

    /// The chevron that opens or closes an app's row, or its empty column for a row with nothing to open.
    @ViewBuilder
    private func chevron(_ row: SystemTableModel.Row, press: (@MainActor () -> Void)?) -> some View {
        if let press {
            let isOpen = open.contains(row.id)
            Button(action: press) {
                Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                    .font(TypeStyle.caption.font)
            }
            .buttonStyle(.sightQuietGlyph)
            .spoken(DropdownSpoken.openButton(name: row.name, isOpen: isOpen))
        } else {
            Color.clear.frame(width: SystemLayout.chevronColumn, height: SystemLayout.chevronColumn)
        }
    }

    /// A process under an open app, on `surface-2` with no line above it (B17's open rows): its name in `data-small`,
    /// `ink-2`, its pid from 16× in the Processes column, and its figures.
    private func processRow(_ process: SystemTableModel.Process) -> some View {
        HStack(spacing: SystemLayout.columnGap) {
            Text(verbatim: process.name)
                .sightType(.dataSmall)
                .foregroundStyle(SightColor.ink2)
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.leading, SystemLayout.glyphSize + SystemLayout.columnGap)
                .frame(maxWidth: .infinity, alignment: .leading)
            Group {
                if depth >= .inspect {
                    Text(verbatim: process.pid)
                        .sightType(.dataSmall)
                        .foregroundStyle(SightColor.ink2)
                        .lineLimit(1)
                        .fixedSize()
                        .frameProbe("table.pid.\(process.id.pid)")
                }
            }
            .frame(width: SystemLayout.processesColumn, alignment: .trailing)
            if showsBar {
                Color.clear.frame(width: SystemLayout.barColumn)
            }
            figure(process.cpu, width: SystemLayout.cpuColumn)
            if showsMemory {
                figure(process.memory, width: SystemLayout.memoryColumn)
            }
            figure(process.power, width: SystemLayout.powerColumn)
            Color.clear.frame(width: SystemLayout.chevronColumn)
        }
        .padding(.horizontal, SystemLayout.panelPaddingAcross)
        .frame(minHeight: SystemLayout.rowHeight)
        .background(SightColor.surface2)
        .frameProbe("table.process.\(process.id.pid)")
        .accessibilityElement(children: .ignore)
        .spoken(process.spoken(showsPID: depth >= .inspect))
    }

    /// "4 more", under the processes of an open app.
    private func moreRow(_ text: String) -> some View {
        Text(verbatim: text)
            .sightType(.caption)
            .foregroundStyle(SightColor.ink3)
            .padding(.leading, SystemLayout.glyphSize + SystemLayout.columnGap + SystemLayout.panelPaddingAcross)
            .frame(maxWidth: .infinity, minHeight: SystemLayout.rowHeight, alignment: .leading)
            .background(SightColor.surface2)
    }

    /// What the list covers and how many processes could not be read (decision #33), under the rows.
    private func coverageRow(_ coverage: SystemTableModel.Coverage) -> some View {
        HStack(spacing: SystemLayout.columnGap) {
            labeled(coverage.scope, isCount: false, probe: "table.coverage.scope")
            Spacer(minLength: SightSpacing.space2)
            labeled(coverage.notReadable, isCount: true, probe: "table.coverage.notReadable")
        }
        .lineLimit(1)
        .padding(.horizontal, SystemLayout.panelPaddingAcross)
        .frame(minHeight: SystemLayout.rowHeight)
        .topHairline()
        .frameProbe("table.coverage")
    }

    /// A label in `caption`, `ink-2`, and its value in `ink`. A count is a number, so it is set in `data`; words ("Your
    /// processes") are text, so they are set in `caption`, like the label they follow.
    private func labeled(_ line: SpokenElement, isCount: Bool, probe: String) -> some View {
        HStack(spacing: SightSpacing.space2) {
            Text(verbatim: line.label).sightType(.caption).foregroundStyle(SightColor.ink2)
            Text(verbatim: line.value)
                .sightType(isCount ? .data : .caption)
                .foregroundStyle(SightColor.ink)
                .frameProbe(probe + ".value")
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .spoken(line)
        .frameProbe(probe)
    }
}

/// A row's bar in the CPU detail's table: its share of the CPU in use in a column of its own, or the empty column when
/// there is none. Hidden from VoiceOver: the row reads the share with its figure.
private struct SystemTableBar: View {
    let bar: RowBar?

    var body: some View {
        Group {
            if let bar {
                ShareBar(parts: [ShareBar.Part(share: bar.filled, fill: .neutral)], height: SystemLayout.barHeight)
            } else {
                Color.clear.frame(height: SystemLayout.barHeight)
            }
        }
        .frame(width: SystemLayout.barColumn)
        .accessibilityHidden(true)
    }
}
