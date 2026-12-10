// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// The CPU dropdown (A7a): usage now; user and system time over the span; each core in the kernel's order; user and
/// system now; the load averages and uptime; the top users by share of the whole Mac's CPU.
public struct CPUDropdownView: View {
    private let model: CPUDropdown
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
        _ model: CPUDropdown,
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
        let usage = readout(model.usage)
        DropdownScaffold(
            title: VitalsText.cpu,
            detail: model.detail(formatter),
            readout: usage,
            onBack: onBack,
            onOpenSystem: onOpenSystem
        ) {
            VStack(spacing: 0) {
                VitalChart(
                    name: VitalsText.cpu,
                    series: [
                        ChartSeries(label: DropdownText.user, metric: model.user, line: .solid),
                        ChartSeries(label: DropdownText.system, metric: model.system, line: .dashed),
                    ],
                    window: model.window,
                    span: model.span
                )
                .frameProbe("chart")
                HairlineDivider()
                VStack(spacing: 0) {
                    CoreBars(cores: model.cores, now: model.now)
                        .frameProbe("cores")
                    userAndSystem
                        .frameProbe("userAndSystem")
                    loadAndUptime
                        .frameProbe("loadAndUptime")
                }
                .background(SightColor.surface1)
                .frameProbe("breakdown")
                HairlineDivider()
                TopUsersSection(
                    list: model.topUsers,
                    detail: DropdownText.byAppShareOfCPU,
                    whole: model.usage.currentValue(at: model.now),
                    open: $open
                )
                .frameProbe("topUsers")
            }
        }
    }

    /// User and system now, with the bar that splits CPU time between them (A7a).
    private var userAndSystem: some View {
        let (user, system) = (readout(model.user), readout(model.system))
        let shares = [model.user, model.system].compactMap { $0.currentValue(at: model.now) }
        return HStack(spacing: SightSpacing.space3) {
            labeled(DropdownText.user, user)
            if shares.count == 2 {
                ShareBar(parts: [
                    ShareBar.Part(share: shares[0], fill: ChartLine.solid.barFill),
                    ShareBar.Part(share: shares[1], fill: ChartLine.dashed.barFill),
                ])
                .frameProbe("userAndSystem.bar")
            } else {
                Spacer(minLength: 0)
            }
            labeled(DropdownText.system, system)
        }
        .padding(.horizontal, SightSpacing.space3)
        .frame(minHeight: SightSize.sizeRowCompact)
        .topHairline()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(DropdownText.userAndSystem)
        .accessibilityValue(VitalsText.listing([
            DropdownText.user, user.spoken, DropdownText.system, system.spoken,
        ]))
    }

    /// The load averages over 1, 5 and 15 minutes, and the uptime.
    private var loadAndUptime: some View {
        let loads = model.loadAverages.prefix(3).map(readout)
        let uptime = uptimeReadout
        return HStack(spacing: SightSpacing.space3) {
            Text(verbatim: DropdownText.loadAverage)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink3)
            HStack(spacing: 0) {
                // Three of the same state without a value say it once.
                let shared = loads.allSatisfy { $0.shown == loads.first?.shown } && !loads.contains { $0.hasValue }
                ForEach(shared ? Array(loads.prefix(1).indices) : Array(loads.indices), id: \.self) { index in
                    if index > 0 {
                        // The frame sets the three values and the dots between them as one run of text, in `ink`.
                        Text(verbatim: " · ")
                            .sightType(.dataSmall)
                            .foregroundStyle(SightColor.ink)
                            .frameProbe("loadAndUptime.separator")
                    }
                    ReadoutText(readout: loads[index])
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(DropdownText.loadAverage)
            .accessibilityValue(DropdownText.loadSpoken(loads.map(\.spoken)))
            Text(verbatim: DropdownText.uptime)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink3)
                .accessibilityHidden(true)
            ReadoutText(readout: uptime, style: .caption)
                .accessibilityLabel(DropdownText.uptime)
                .accessibilityValue(uptime.spoken)
        }
        .lineLimit(1)
        .padding(.horizontal, SightSpacing.space3)
        .frame(minHeight: SightSize.sizeRowCompact)
        .topHairline()
    }

    /// The time from the boot time to now, through the formatter ("6 days"), or what stands in its place.
    private var uptimeReadout: VitalReadout {
        switch model.bootTime {
        case let .known(boot):
            let seconds = model.now.timeIntervalSince(boot)
            guard seconds.isFinite, seconds >= 0, seconds < Self.longestUptime else {
                return VitalReadout(shown: .invalid, spoken: VitalsText.invalidSpoken)
            }
            let text = formatter.duration(.seconds(seconds))
            return VitalReadout(shown: .text(text), spoken: text)
        case .unknown(.notReported):
            return VitalReadout(shown: .placeholderBlock, spoken: VitalsText.notReadYetSpoken)
        case .unknown(.notCovered):
            return VitalReadout(shown: .word(VitalsText.unavailableShown), spoken: VitalsText.unavailableSpoken(nil))
        }
    }

    /// Longer than any Mac has run: an uptime past it cannot be right (a thousand years).
    private static let longestUptime: TimeInterval = 1000 * 365 * 86400

    /// A label in `caption`, `ink-2`, and its value in `data-small` (A7a: "User 17%").
    private func labeled(_ label: String, _ readout: VitalReadout) -> some View {
        HStack(spacing: SightSpacing.space1) {
            Text(verbatim: label)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink2)
            ReadoutText(readout: readout)
        }
        .fixedSize()
    }

    private func readout(_ metric: VitalMetric) -> VitalReadout {
        VitalReadout(metric: metric, window: model.window, scale: .fraction, formatter: formatter)
    }
}

/// One bar for each core, in the kernel's order, under the label "Cores" (A7a). A core with a value has its bar
/// and its piece of baseline in `line`; a core with none has neither, so it never reads as zero.
struct CoreBars: View {
    let cores: [VitalMetric]
    let now: Date

    @Environment(\.sightFormatter) private var formatter

    var body: some View {
        let values = cores.map { $0.currentValue(at: now) }
        VStack(alignment: .leading, spacing: SightSpacing.space1) {
            Text(verbatim: DropdownText.cores)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink2)
            GeometryReader { proxy in
                let width = Self.barWidth(count: values.count, room: proxy.size.width)
                HStack(alignment: .bottom, spacing: DropdownLayout.coreBarGap) {
                    ForEach(values.indices, id: \.self) { index in
                        bar(values[index]).frame(width: width)
                    }
                }
            }
            .frame(height: DropdownLayout.coreBarsHeight)
            .frameProbe("cores.bars")
        }
        .padding(.vertical, SightSpacing.space2)
        .padding(.horizontal, SightSpacing.space3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(DropdownText.cores)
        .accessibilityValue(Self.spoken(values, formatter: formatter))
    }

    /// A core's bar over its baseline, or nothing.
    @ViewBuilder
    private func bar(_ value: Double?) -> some View {
        if let value {
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                Rectangle()
                    .fill(SightColor.ink3)
                    .frame(height: CGFloat(value) * (DropdownLayout.coreBarsHeight - HairlineDivider.width))
                Rectangle()
                    .fill(SightColor.line)
                    .frame(height: HairlineDivider.width)
            }
        } else {
            Color.clear
        }
    }

    /// Each bar's width: as wide as the frame's when they fit, narrower when there are more cores to share the room.
    static func barWidth(count: Int, room: CGFloat) -> CGFloat {
        guard count > 0 else { return 0 }
        let shared = (room - DropdownLayout.coreBarGap * CGFloat(count - 1)) / CGFloat(count)
        return max(min(DropdownLayout.coreBarMaximumWidth, shared), 0)
    }

    /// "12 cores, from 6% to 44%", and how many have no reading.
    static func spoken(_ values: [Double?], formatter: SightFormatter) -> String {
        let known = values.compactMap(\.self)
        let missing = values.count - known.count
        return DropdownText.coresSpoken(
            count: DropdownText.coreCount(formatter.count(values.count), isOne: values.count == 1),
            lowest: known.min().map { formatter.spokenPercent(fraction: $0) },
            highest: known.max().map { formatter.spokenPercent(fraction: $0) },
            missing: missing > 0 ? formatter.count(missing) : nil
        )
    }
}
