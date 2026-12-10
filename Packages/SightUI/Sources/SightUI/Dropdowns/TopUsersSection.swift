// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// The top users of a dropdown (A7, decision #33): up to five apps and lone processes, an app opening to its
/// processes, then what the list covers and, for CPU, what it does not account for.
///
/// Before the first pass the rows are skeletons at their final size; when per-process figures cannot be read at all,
/// one row says so. A row's bar is its share of the Mac's figure (`whole`) where there is one; its figure is never
/// cut. Which rows are open is held by the dropdown, so it survives the middle starting to scroll.
struct TopUsersSection: View {
    let list: Observed<ProcessList>
    let detail: String
    /// The Mac's figure in the list's unit, which a row's bar is a share of: CPU in use, memory in use.
    let whole: Double?
    @Binding var open: Set<ProcessList.RowID>

    @Environment(\.sightFormatter) private var formatter

    var body: some View {
        VStack(spacing: 0) {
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
                ForEach(list.rows) { item in
                    userRow(item, measure: list.measure)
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

    /// An app or lone process: its glyph, name, bar, figure and, for an app, the button that opens it.
    private func userRow(_ item: ProcessList.Row, measure: ProcessList.Measure) -> some View {
        let name = shownName(item.name)
        let figure = written(.known(item.figure), measure)
        let share = whole.flatMap { whole in whole > 0 && item.figure.isFinite ? item.figure / whole : nil }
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
                Group {
                    if let share {
                        ShareBar(parts: [ShareBar.Part(share: share, fill: .neutral)])
                    } else {
                        Color.clear.frame(height: DropdownLayout.barHeight)
                    }
                }
                .frame(width: DropdownLayout.rowBarWidth)
                ReadoutText(readout: figure, style: .data)
                    .frame(minWidth: DropdownLayout.figureWidth, alignment: .trailing)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name)
            .accessibilityValue(DropdownText.rowSpoken(
                figure.spoken,
                share: share.map { formatter.spokenPercent(fraction: $0) },
                of: measure
            ))
            openButton(item, name: name)
        }
        .topHairline()
    }

    /// The chevron that opens or closes an app's row, or its empty column for a row with nothing to open.
    @ViewBuilder
    private func openButton(_ item: ProcessList.Row, name: String) -> some View {
        if item.canOpen {
            let isOpen = open.contains(item.id)
            Button {
                if isOpen {
                    open.remove(item.id)
                } else {
                    open.insert(item.id)
                }
            } label: {
                Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                    .font(TypeStyle.caption.font)
            }
            .buttonStyle(.sightQuietGlyph)
            .accessibilityLabel(isOpen ? DropdownText.hideProcesses(name) : DropdownText.showProcesses(name))
        } else {
            Color.clear.frame(width: SightSize.sizeHit, height: SightSize.sizeHit)
        }
    }

    /// A process under an open app: its name in `data-small`, `ink-2`, and its figure (A7: rows without a line).
    private func memberRow(_ member: ProcessList.Member, measure: ProcessList.Measure) -> some View {
        let name = shownName(member.name)
        let figure = written(member.figure, measure)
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
        .accessibilityLabel(name)
        .accessibilityValue(figure.spoken)
    }

    /// What the list covers and how many it could not read; how many have no figure yet; and for CPU the share no
    /// listed process accounts for, whose label names no owner.
    @ViewBuilder
    private func coverage(_ list: ProcessList) -> some View {
        row {
            labeled(
                DropdownText.covers,
                value: list.scope == .yourProcesses
                    ? DropdownText.yourProcesses
                    : DropdownText.allProcesses
            )
            labeled(DropdownText.couldNotBeRead, value: formatter.count(list.notReadable))
        }
        .topHairline()
        if list.unranked > 0 {
            row {
                labeled(DropdownText.notMeasuredYet, value: formatter.count(list.unranked))
                Spacer(minLength: 0).frame(maxWidth: .infinity)
            }
            .topHairline()
        }
        if let notInList = list.notInList {
            let readout = written(notInList, list.measure)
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
            .accessibilityLabel(DropdownText.notInList)
            .accessibilityValue(readout.spoken)
            .accessibilityHint(DropdownText.notInListHelp)
            .help(DropdownText.notInListHelp)
            .frameProbe("topUsers.notInList")
        }
    }

    /// A label in `caption`, `ink-2`, and its value in `caption`, `ink`, as one VoiceOver element, taking half the row.
    private func labeled(_ label: String, value: String) -> some View {
        HStack(spacing: SightSpacing.space1) {
            Text(verbatim: label).foregroundStyle(SightColor.ink2)
            Spacer(minLength: 0)
            Text(verbatim: value).foregroundStyle(SightColor.ink)
        }
        .sightType(.caption)
        .lineLimit(1)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(value)
    }

    // MARK: Values

    /// A figure as written, or what stands in its place. Unknown is never zero.
    private func written(_ figure: Observed<Double>, _ measure: ProcessList.Measure) -> VitalReadout {
        switch figure {
        case let .known(value):
            guard let (shown, spoken) = VitalReadout.written(value, measure.unit, formatter, compactRates: false)
            else { return VitalReadout(shown: .invalid, spoken: VitalsText.invalidSpoken) }
            return VitalReadout(shown: shown, spoken: spoken)
        case .unknown(.notReported):
            return VitalReadout(shown: .word(VitalsText.noReadingShown), spoken: VitalsText.noReadingSpoken)
        case .unknown(.notCovered):
            return VitalReadout(shown: .word(VitalsText.unavailableShown), spoken: VitalsText.unavailableSpoken(nil))
        }
    }

    /// A name read from the system, as plain text, or "No readable name".
    private func shownName(_ name: Observed<ObservedString>) -> String {
        switch name {
        case let .known(text): ObservedText.shown(text)
        case .unknown: ObservedText.unreadable
        }
    }
}
