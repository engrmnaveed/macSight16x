// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// The memory dropdown (A7b): the share in use now; app, wired and compressed memory over the span; the pressure in
/// words; a bar of installed memory with each part's share; swap; the top users by memory footprint.
///
/// The bar is as wide as installed memory and each part takes its own share of it. The rest is left unfilled and
/// unlabeled, because used is not the sum of the three parts (decision #32): nothing in the bar claims they add up
/// to it. There is no pressure bar: a level that moves between the system's three needs an undocumented interface.
public struct MemoryDropdownView: View {
    private let model: MemoryDropdown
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
        DropdownScaffold(
            title: VitalsText.memory,
            detail: detail,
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
                    pressure
                        .frameProbe("pressure")
                    partsBar
                        .frameProbe("partsBar")
                    HStack(spacing: SightSpacing.space3) {
                        part(DropdownText.app, .solid, readout(model.app))
                        part(DropdownText.wired, .dashed, readout(model.wired))
                    }
                    .modifier(BreakdownRow())
                    HStack(spacing: SightSpacing.space3) {
                        part(DropdownText.compressed, .dotted, readout(model.compressed))
                        part(DropdownText.swapUsed, nil, swapReadout)
                    }
                    .modifier(BreakdownRow())
                }
                .background(SightColor.surface1)
                .frameProbe("breakdown")
                HairlineDivider()
                TopUsersSection(
                    list: model.topUsers,
                    detail: DropdownText.byAppMemoryInUse,
                    whole: model.used.currentValue(at: model.now),
                    open: $open
                )
                .frameProbe("topUsers")
            }
        }
    }

    /// "14.6 GB used of 24 GB", when both are known.
    private var detail: String? {
        guard let used = model.used.currentValue(at: model.now),
              let usedBytes = Int64(exactly: used.rounded()),
              case let .known(installed) = model.installed,
              let installedText = formatter.installedMemoryQuantity(installed)?.text,
              let usedText = formatter.memorySizeQuantity(usedBytes)?.text
        else { return nil }
        return DropdownText.usedOf(usedText, installedText)
    }

    /// The pressure in words, or the state in its place (A7b: no line above it).
    private var pressure: some View {
        let shown = pressureReadout
        return HStack(spacing: SightSpacing.space3) {
            Text(verbatim: DropdownText.pressure)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink3)
                .frame(width: DropdownLayout.pressureLabelWidth, alignment: .leading)
            ReadoutText(readout: shown, style: .bodyStrong)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, SightSpacing.space3)
        .frame(minHeight: SightSize.sizeRowCompact)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(DropdownText.pressure)
        .accessibilityValue(shown.spoken)
        .helpTag(shown.help)
    }

    private var pressureReadout: VitalReadout {
        let word = { (text: String) in VitalReadout(shown: .text(text), spoken: text) }
        switch model.pressure {
        case .notReadYet:
            return VitalReadout(shown: .placeholderBlock, spoken: VitalsText.notReadYetSpoken)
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

    /// Installed memory as a bar: app, wired and compressed each as a share of it, the rest unfilled. Drawn only when
    /// all three and the installed size are known and the parts fit inside it; otherwise nothing is drawn.
    private var partsBar: some View {
        let parts = [model.app, model.wired, model.compressed].compactMap { $0.currentValue(at: model.now) }
        let installed: Double? = if case let .known(bytes) = model.installed, bytes > 0 {
            Double(bytes)
        } else {
            nil
        }
        let fits = installed.map { parts.count == 3 && parts.reduce(0, +) <= $0 * (1 + 1e-9) } ?? false
        return VStack(spacing: 0) {
            HairlineDivider()
            Group {
                if fits, let installed {
                    ShareBar(
                        parts: zip(parts, [ChartLine.solid, .dashed, .dotted]).map {
                            ShareBar.Part(share: $0 / installed, fill: $1.barFill)
                        },
                        height: DropdownLayout.tallBarHeight
                    )
                    .frameProbe("partsBar.bar")
                } else {
                    Color.clear.frame(height: DropdownLayout.tallBarHeight)
                }
            }
            .padding(.vertical, SightSpacing.space2)
            .padding(.horizontal, SightSpacing.space3)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(DropdownText.memoryInUse)
        .accessibilityValue(partsSpoken)
        .accessibilityHidden(!fits)
    }

    /// "Of 24 gigabytes: app, 9.8 gigabytes, wired, 3.1 gigabytes, compressed, 1.7 gigabytes".
    private var partsSpoken: String {
        guard case let .known(installed) = model.installed,
              let whole = formatter.installedMemoryQuantity(installed)?.spokenText
        else { return "" }
        let parts = [
            (DropdownText.app, model.app), (DropdownText.wired, model.wired),
            (DropdownText.compressed, model.compressed),
        ].map { VitalsText.listing([$0.0, readout($0.1).spoken]) }
        return DropdownText.memoryBarSpoken(installed: whole, parts: parts)
    }

    /// Swap in use, or "None" while no swap is set up.
    private var swapReadout: VitalReadout {
        if model.swapTotal.currentValue(at: model.now) == 0 {
            return VitalReadout(shown: .text(DropdownText.swapNone), spoken: DropdownText.swapNone)
        }
        return readout(model.swapUsed)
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
        .accessibilityLabel(label)
        .accessibilityValue(value.spoken)
    }

    private func readout(_ metric: VitalMetric) -> VitalReadout {
        VitalReadout(metric: metric, window: model.window, scale: .fraction, formatter: formatter)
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
