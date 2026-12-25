// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// The top users of a dropdown (A7, decision #33): up to five apps and lone processes, an app opening to its
/// processes, then what the list covers and, for CPU, what it does not account for.
///
/// Before the first pass the rows are skeletons at their final size; when per-process figures cannot be read at all,
/// one row says so. A row's bar is its share of the Mac's figure (`whole`) where there is one (`RowBar`); a list of
/// disk or power has no whole, so its rows draw no bar and give the room to the name. A figure is never cut. Which rows
/// are open is held by the dropdown, so it survives the middle starting to scroll.
///
/// Built again only when the list, its detail, the whole or the open rows change (`View.equatable()`): in Glance, when
/// a new per-process pass comes, not every second (docs/engineering/views.md §6.10).
struct TopUsersSection: View, Equatable {
    let list: Observed<ProcessList>
    let detail: String
    /// The Mac's figure in the list's unit, which a row's bar is a share of: CPU in use, memory in use. `nil` for a
    /// list of disk or power, which has none.
    let whole: Double?
    @Binding var open: Set<ProcessList.RowID>
    /// The rows open when the section was made, to tell one section from the next.
    private let openRows: Set<ProcessList.RowID>

    @Environment(\.sightFormatter) private var formatter
    @Environment(\.dropdownBuilds) private var builds

    init(list: Observed<ProcessList>, detail: String, whole: Double?, open: Binding<Set<ProcessList.RowID>>) {
        self.list = list
        self.detail = detail
        self.whole = whole
        _open = open
        openRows = open.wrappedValue
    }

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.list == rhs.list && lhs.detail == rhs.detail && lhs.whole == rhs.whole && lhs.openRows == rhs.openRows
    }

    var body: some View {
        builds?.count(.topUsers)
        return VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                // `.lbl` in the frame is 11/14 semibold, which no type token is; `caption` is the nearest.
                Text(verbatim: DropdownText.topUsers)
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink3)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: SightSpacing.space2)
                Text(verbatim: detail)
                    .sightType(.micro)
                    .foregroundStyle(SightColor.ink3)
            }
            .lineLimit(1)
            .padding(.top, SightSpacing.space2)
            .padding(.bottom, SightSpacing.space1)
            .padding(.horizontal, SightSpacing.space3)
            switch list {
            case .unknown(.notReported):
                VStack(spacing: 0) {
                    ForEach(0 ..< ProcessList.maximumRows, id: \.self) { _ in
                        row { PlaceholderBlock().frame(maxWidth: .infinity, alignment: .leading) }.topHairline()
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(DropdownText.topUsers)
                .accessibilityValue(VitalsText.notReadYetSpoken)
            case .unknown(.notCovered):
                row {
                    Text(verbatim: VitalsText.unavailableShown)
                        .sightType(.caption)
                        .foregroundStyle(SightColor.ink3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .topHairline()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(DropdownText.topUsers)
                .accessibilityValue(VitalsText.unavailableSpoken(nil))
            case let .known(list):
                ForEach(Array(list.rows.enumerated()), id: \.element.id) { place, item in
                    userRow(item, place: place, measure: list.measure)
                    if open.contains(item.id) {
                        ForEach(item.members) { member in
                            memberRow(member, measure: list.measure)
                        }
                        if item.moreMembers > 0 {
                            row {
                                Text(verbatim: DropdownText.more(formatter.count(item.moreMembers)))
                                    .sightType(.caption)
                                    .foregroundStyle(SightColor.ink3)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.leading, DropdownLayout.iconSize + SightSpacing.space2)
                            }
                        }
                    }
                }
                coverage(list)
            }
        }
        .background(SightColor.surface1)
    }

    // MARK: Rows

    /// A row of the list: 28 pt at the least, 12 pt in from each side (A7: `.tr`).
    private func row(@ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: SightSpacing.space2) { content() }
            .padding(.horizontal, SightSpacing.space3)
            .frame(minHeight: SightSize.sizeRowCompact)
    }

    /// An app or lone process: its glyph, name, bar, figure and, for an app, the button that opens it. A click anywhere
    /// in an app's row does what its button does; one on a process under it does nothing.
    private func userRow(_ item: ProcessList.Row, place: Int, measure: ProcessList.Measure) -> some View {
        let toggle = toggle(item)
        let name = ProcessList.shownName(item.name)
        let figure = measure.readout(.known(item.figure), formatter: formatter)
        let bar = RowBar(figure: item.figure, whole: whole, unit: measure.unit)
        let isApp = if case .app = item.id {
            true
        } else {
            false
        }
        return row {
            HStack(spacing: SightSpacing.space2) {
                ProcessGlyph(isApp: isApp)
                Text(verbatim: name)
                    .sightType(.bodyStrong)
                    .foregroundStyle(SightColor.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if measure.drawsBar {
                    Group {
                        if let bar {
                            ShareBar(parts: [ShareBar.Part(share: bar.filled, fill: .neutral)])
                        } else {
                            Color.clear.frame(height: DropdownLayout.barHeight)
                        }
                    }
                    .frame(width: DropdownLayout.rowBarWidth)
                    .frameProbe("topUsers.row.\(place).bar")
                }
                ReadoutText(readout: figure, style: .data)
                    .frame(minWidth: DropdownLayout.figureWidth, alignment: .trailing)
            }
            .accessibilityElement(children: .ignore)
            .spoken(DropdownSpoken.row(item, measure: measure, whole: whole, formatter: formatter))
            openButton(isOpen: open.contains(item.id), name: name, press: toggle)
        }
        .rowClick("topUsers.row.\(place)", shape: .band, press: toggle)
        .topHairline()
        .frameProbe("topUsers.row.\(place)")
    }

    /// Opens an app's row, or closes it. `nil` for a row with nothing to open.
    private func toggle(_ item: ProcessList.Row) -> (@MainActor () -> Void)? {
        guard item.canOpen else { return nil }
        return {
            if open.contains(item.id) {
                open.remove(item.id)
            } else {
                open.insert(item.id)
            }
        }
    }

    /// The chevron that opens or closes an app's row, or its empty column for a row with nothing to open.
    @ViewBuilder
    private func openButton(isOpen: Bool, name: String, press: (@MainActor () -> Void)?) -> some View {
        if let press {
            Button(action: press) {
                Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                    .font(TypeStyle.caption.font)
            }
            .buttonStyle(.sightQuietGlyph)
            .spoken(DropdownSpoken.openButton(name: name, isOpen: isOpen))
        } else {
            Color.clear.frame(width: SightSize.sizeHit, height: SightSize.sizeHit)
        }
    }

    /// A process under an open app: its name in `data-small`, `ink-2`, and its figure (A7: rows without a line).
    private func memberRow(_ member: ProcessList.Member, measure: ProcessList.Measure) -> some View {
        let name = ProcessList.shownName(member.name)
        let figure = measure.readout(member.figure, formatter: formatter)
        return row {
            Color.clear.frame(width: DropdownLayout.iconSize)
            Text(verbatim: name)
                .sightType(.dataSmall)
                .foregroundStyle(SightColor.ink2)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            ReadoutText(readout: figure, style: .data)
                .frame(minWidth: DropdownLayout.figureWidth, alignment: .trailing)
            Color.clear.frame(width: SightSize.sizeHit)
        }
        .accessibilityElement(children: .ignore)
        .spoken(SpokenElement(label: name, value: figure.spoken))
    }

    /// What the list covers, how many it could not read and how many have no figure yet, a row each; and for CPU the
    /// share no listed process accounts for, whose label names no owner.
    @ViewBuilder
    private func coverage(_ list: ProcessList) -> some View {
        let lines = DropdownSpoken.coverage(list, formatter: formatter)
        ForEach(lines.indices, id: \.self) { index in
            labeled(lines[index]).frameProbe("topUsers.coverage.\(index)")
        }
        if let notInList = list.notInList {
            let readout = list.measure.readout(notInList, formatter: formatter)
            row {
                Text(verbatim: DropdownText.notInList)
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ReadoutText(readout: readout, style: .data)
                    .frame(minWidth: DropdownLayout.figureWidth, alignment: .trailing)
                Color.clear.frame(width: SightSize.sizeHit)
            }
            .topHairline()
            .accessibilityElement(children: .ignore)
            .spoken(DropdownSpoken.notInList(notInList, formatter: formatter))
            .help(DropdownText.notInListHelp)
            .frameProbe("topUsers.notInList")
        }
    }

    /// A row of its own with a label in `caption`, `ink-2`, and its value in `data`, `ink`, in the figures' column,
    /// as one VoiceOver element: the pattern of "Not in this list" and of the breakdown's rows. What is drawn is what
    /// is read.
    private func labeled(_ line: SpokenElement) -> some View {
        row {
            Text(verbatim: line.label)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: line.value)
                .sightType(.data)
                .foregroundStyle(SightColor.ink)
                .fixedSize()
                .frame(minWidth: DropdownLayout.figureWidth, alignment: .trailing)
            Color.clear.frame(width: SightSize.sizeHit)
        }
        .lineLimit(1)
        .topHairline()
        .accessibilityElement(children: .ignore)
        .spoken(line)
    }
}

/// A top user's bar beside its figure: how much of it is filled, and the share VoiceOver reads (views.md §2).
struct RowBar: Hashable {
    /// The filled part of the bar, from 0 to 1.
    let filled: Double
    /// The share read out; `nil` for a figure above the whole, whose bar is full and whose figure is read alone.
    let spokenShare: Double?

    /// The bar of a figure as a share of the Mac's own figure, or `nil` for no bar: no bar is drawn and no share is
    /// read for a figure or a whole that cannot be right in its unit (decision #37 d), or with no whole to compare.
    /// The two come from separate reads, so a figure can be above the whole: its bar is full, and no share above
    /// 100% is ever read. A measure with no unit (disk, power: `ProcessList.Measure.unit`) has no bar at all.
    init?(figure: Double, whole: Double?, unit: VitalUnit?) {
        guard let unit, let value = unit.value(of: figure), let whole, let total = unit.value(of: whole) else {
            return nil
        }
        if value > total {
            self.init(filled: 1, spokenShare: nil)
        } else if total > 0 {
            self.init(filled: value / total, spokenShare: value / total)
        } else {
            return nil
        }
    }

    init(filled: Double, spokenShare: Double?) {
        self.filled = filled
        self.spokenShare = spokenShare
    }
}
