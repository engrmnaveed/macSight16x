// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// The memory dropdown (A7b): the share in use now; app, wired and compressed memory over the span; the pressure in
/// words; a bar of installed memory with each part's share; swap; the top users by memory footprint.
///
/// The bar is as wide as installed memory and each part takes its own share of it. The rest is left unfilled and
/// unlabeled, because used is not the sum of the three parts (decision #32): nothing in the bar claims they add up
/// to it. When the bar cannot be drawn its row is left out, so no empty band stands in its place. There is no
/// pressure bar: a level that moves between the system's three needs an undocumented interface.
///
/// Glance gives it a new model each second. Each part is made from what it shows alone, and is built again only when
/// that changes (docs/engineering/views.md §6.10), as the CPU dropdown's are.
public struct MemoryDropdownView: View {
    private let model: MemoryDropdown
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
        _ model: MemoryDropdown,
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
            title: VitalsText.memory,
            detail: model.detail(formatter),
            readout: readout(model.usedShare),
            onBack: onBack,
            onOpenSystem: onOpenSystem
        ) {
            VStack(spacing: 0) {
                VitalChart(
                    name: VitalsText.memory,
                    series: [
                        ChartSeries(label: DropdownText.app, metric: model.app, line: .solid),
                        ChartSeries(label: DropdownText.wired, metric: model.wired, line: .dashed),
                        ChartSeries(label: DropdownText.compressed, metric: model.compressed, line: .dotted),
                    ],
                    window: model.window,
                    span: model.span
                )
                .frameProbe("chart")
                HairlineDivider()
                VStack(spacing: 0) {
                    PressureRow(state: model.pressure)
                        .equatable()
                        .frameProbe("pressure")
                    if let shares = model.barShares(), let spoken = DropdownSpoken.memoryBar(
                        model,
                        formatter: formatter
                    ) {
                        PartsBarRow(shares: shares, spoken: spoken)
                            .equatable()
                            .frameProbe("partsBar")
                    }
                    PartsRows(
                        app: readout(model.app),
                        wired: readout(model.wired),
                        compressed: readout(model.compressed),
                        swap: swapReadout
                    )
                    .equatable()
                }
                .background(SightColor.surface1)
                .frameProbe("breakdown")
                HairlineDivider()
                TopUsersSection(
                    list: model.topUsers,
                    detail: DropdownText.byAppMemoryInUse,
                    whole: model.topUsersWhole,
                    open: $open
                )
                .equatable()
                .frameProbe("topUsers")
            }
        }
    }

    /// The pressure as drawn and read: its level in words, or the state in its place.
    static func pressureReadout(_ state: MemoryPressureState) -> VitalReadout {
        let word = { (text: String) in VitalReadout(shown: .text(text), spoken: text) }
        switch state {
        case .notReadYet:
            return VitalReadout(shown: .word(DropdownText.notReportedYet), spoken: DropdownText.notReportedYetSpoken)
        case let .unavailable(reason):
            return VitalReadout(
                shown: .word(VitalsText.unavailableShown),
                spoken: VitalsText.unavailableSpoken(reason),
                help: reason.map(VitalsText.unavailableHelp)
            )
        case .noReading:
            return VitalReadout(shown: .word(VitalsText.noReadingShown), spoken: VitalsText.noReadingSpoken)
        case .normal: return word(DropdownText.normal)
        case .elevated: return word(DropdownText.elevated)
        case .high: return word(DropdownText.high)
        }
    }

    /// Swap in use, or "None" while no swap is set up.
    private var swapReadout: VitalReadout {
        if model.swapTotal.currentValue(at: model.now) == 0 {
            return VitalReadout(shown: .text(DropdownText.swapNone), spoken: DropdownText.swapNone)
        }
        return readout(model.swapUsed)
    }

    private func readout(_ metric: VitalMetric) -> VitalReadout {
        .dropdownValue(metric, at: model.now, formatter: formatter)
    }
}

/// The pressure in words, or the state in its place (A7b: no line above it). Until the system first reports a level,
/// which can take a whole session, a quiet "Not reported yet" in `ink-2`: not a skeleton, since nothing is loading.
struct PressureRow: View, Equatable {
    let state: MemoryPressureState

    @Environment(\.dropdownBuilds) private var builds

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.state == rhs.state
    }

    var body: some View {
        builds?.count(.pressure)
        let shown = MemoryDropdownView.pressureReadout(state)
        return HStack(spacing: SightSpacing.space3) {
            Text(verbatim: DropdownText.pressure)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink3)
                .frame(width: DropdownLayout.pressureLabelWidth, alignment: .leading)
            Group {
                if state == .notReadYet {
                    Text(verbatim: DropdownText.notReportedYet)
                        .sightType(.caption)
                        .foregroundStyle(SightColor.ink2)
                        .lineLimit(1)
                        .fixedSize()
                } else {
                    ReadoutText(readout: shown, style: .bodyStrong)
                }
            }
            .frameProbe("pressure.value")
            Spacer(minLength: 0)
        }
        .padding(.horizontal, SightSpacing.space3)
        .frame(minHeight: SightSize.sizeRowCompact)
        .accessibilityElement(children: .ignore)
        .spoken(DropdownSpoken.pressure(shown))
        .helpTag(shown.help)
    }
}

/// Installed memory as a bar, under a line: app, wired and compressed each as a share of it, the rest unfilled. Drawn
/// only when all three and the installed size are known and the parts fit inside it; otherwise the dropdown leaves the
/// row out, line and all.
struct PartsBarRow: View, Equatable {
    /// App, wired and compressed memory, each as a share of installed memory.
    let shares: [Double]
    let spoken: SpokenElement

    @Environment(\.dropdownBuilds) private var builds

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.shares == rhs.shares && lhs.spoken == rhs.spoken
    }

    var body: some View {
        builds?.count(.partsBar)
        return VStack(spacing: 0) {
            HairlineDivider()
            ShareBar(
                parts: zip(shares, [ChartLine.solid, .dashed, .dotted]).map {
                    ShareBar.Part(share: $0, fill: $1.barFill)
                },
                height: DropdownLayout.tallBarHeight
            )
            .frameProbe("partsBar.bar")
            .padding(.vertical, SightSpacing.space2)
            .padding(.horizontal, SightSpacing.space3)
        }
        .accessibilityElement(children: .ignore)
        .spoken(spoken)
    }
}

/// App and wired memory, then compressed memory and swap, each with its key or label and its value now (A7b).
struct PartsRows: View, Equatable {
    let app: VitalReadout
    let wired: VitalReadout
    let compressed: VitalReadout
    /// Swap in use, or "None" while no swap is set up.
    let swap: VitalReadout

    @Environment(\.dropdownBuilds) private var builds

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.app == rhs.app && lhs.wired == rhs.wired && lhs.compressed == rhs.compressed && lhs.swap == rhs.swap
    }

    var body: some View {
        builds?.count(.parts)
        return VStack(spacing: 0) {
            HStack(spacing: SightSpacing.space3) {
                part(DropdownText.app, .solid, app)
                part(DropdownText.wired, .dashed, wired)
            }
            .modifier(BreakdownRow())
            HStack(spacing: SightSpacing.space3) {
                part(DropdownText.compressed, .dotted, compressed)
                part(DropdownText.swapUsed, nil, swap)
            }
            .modifier(BreakdownRow())
        }
    }

    /// One half of a breakdown row: a legend key or a plain label, then its value (A7b: `.key`, `.num`).
    private func part(_ label: String, _ line: ChartLine?, _ value: VitalReadout) -> some View {
        HStack(spacing: SightSpacing.space1) {
            if let line {
                ChartKey(label: label, line: line)
            } else {
                Text(verbatim: label)
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink2)
            }
            Spacer(minLength: 0)
            ReadoutText(readout: value, style: .data)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .spoken(SpokenElement(label: label, value: value.spoken))
    }
}

/// A row of the breakdown: 28 pt at the least, 12 pt in from each side, a line along its top (A7: `.tr`).
struct BreakdownRow: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, SightSpacing.space3)
            .frame(minHeight: SightSize.sizeRowCompact)
            .topHairline()
    }
}
