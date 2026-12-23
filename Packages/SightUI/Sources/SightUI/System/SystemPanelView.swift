// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// One panel of the System overview (B16): a card with its header, a chart or what stands in its place, and the apps
/// that use the most, or the Sensors panel's figures.
///
/// Every panel is drawn from its `SystemPanelModel`, so all are the same view with different words and lines. The
/// CPU panel is a button that opens the CPU detail (B17); the others are not buttons. A panel in a state without
/// values says so in its own words (copy guide §5): skeletons at its final size while its source has not answered, and
/// "Unavailable" with the cause where it cannot be read.
struct SystemPanelView: View {
    let model: SystemPanelModel
    let range: ChartRange
    let window: DateInterval
    /// The caption under the chart, `nil` where it is said once under the grid.
    let caption: String?
    let onOpen: (@MainActor () -> Void)?

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let onOpen {
                Button(action: onOpen) { Color.clear }
                    .buttonStyle(SystemPanelButtonStyle())
                    .accessibilityLabel(model.label)
                    .accessibilityHint(SystemText.showsCPUDetail)
            } else {
                Color.clear.systemCard()
            }
            content
                .padding(.horizontal, SystemLayout.panelPaddingAcross)
                .padding(.vertical, SystemLayout.panelPaddingDown)
                // The panel's own parts are not controls; the button behind them takes the click.
                .allowsHitTesting(onOpen == nil)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .frameProbe("panel.\(model.id.rawValue)")
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: SystemLayout.panelGap) {
            header
            switch model.state {
            case .loading:
                SystemSkeleton(height: SystemLayout.chartHeight)
                    .frameProbe("panel.\(model.id.rawValue).chart")
                // It is true before the first reading too, and holds its place.
                readingNote
            case .unavailable:
                if let note = model.unavailableNote {
                    SystemUnavailableNote(text: note)
                        .frameProbe("panel.\(model.id.rawValue).chart")
                }
            case .normal:
                if !model.lines.isEmpty {
                    SystemChart(
                        lines: model.lines,
                        window: window,
                        scale: model.scale,
                        keys: model.keys,
                        spoken: model.chartSpoken,
                        audio: model.audio,
                        probe: "panel.\(model.id.rawValue)"
                    )
                    .frameProbe("panel.\(model.id.rawValue).chart")
                }
                note
            }
            users
            if let readings = model.readings {
                SystemReadingRows(
                    readings: readings,
                    missingNote: model.missingNote,
                    probe: "panel.\(model.id.rawValue)"
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    // MARK: Header

    private var header: some View {
        Group {
            switch model.state {
            case .loading:
                SystemPanelHeader(
                    label: model.label,
                    alignment: .center,
                    hasDetail: false,
                    probe: "panel.\(model.id.rawValue).header"
                ) {
                    SystemSkeleton(width: SystemLayout.skeletonValue.width, height: SystemLayout.skeletonValue.height)
                } detail: {
                    EmptyView()
                }
            case .unavailable, .normal:
                headerValues
            }
        }
        .accessibilityElement(children: .ignore)
        .spoken(model.headerSpoken)
        .accessibilityAddTraits(.isHeader)
        .helpTag(model.help)
    }

    @ViewBuilder
    private var headerValues: some View {
        if let rates = model.rates {
            // Received in `stat`, sent in `body-strong`; where they do not share a line the sent rate takes the next.
            SystemPanelHeader(label: model.label, probe: "panel.\(model.id.rawValue).header") {
                SystemRateValue(direction: .received, readout: rates.received, style: .stat)
            } detail: {
                SystemRateValue(direction: .sent, readout: rates.sent, style: .bodyStrong)
            }
        } else {
            let detail = model.detail
            SystemPanelHeader(
                label: model.label,
                alignment: model.bar == nil ? .firstTextBaseline : .center,
                hasDetail: detail != nil,
                probe: "panel.\(model.id.rawValue).header"
            ) {
                if let value = model.value {
                    SystemStatValue(readout: value)
                }
            } detail: {
                HStack(spacing: SystemLayout.headerGap) {
                    if let detail {
                        Text(verbatim: detail)
                            .sightType(.caption)
                            .foregroundStyle(SightColor.ink3)
                            .lineLimit(1)
                            .fixedSize()
                    }
                    if let bar = model.bar {
                        usedBar(bar)
                    }
                }
            }
        }
    }

    /// The disk's bar of used space (B16: `.hbar`, 6 pt), as wide as the room left in the header.
    private func usedBar(_ bar: SystemPanelModel.Bar) -> some View {
        ShareBar(parts: [ShareBar.Part(share: bar.used, fill: .neutral)], height: SystemLayout.barHeight)
            .frame(minWidth: SystemLayout.barMinimumWidth, idealWidth: SystemLayout.barMinimumWidth)
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
            .frameProbe("panel.disk.bar")
    }

    // MARK: Under the chart

    /// When the chart's figures are read: the Sensors panel's.
    @ViewBuilder
    private var readingNote: some View {
        if let reading = model.readingLine {
            Text(verbatim: reading)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frameProbe("panel.\(model.id.rawValue).readingLine")
        }
    }

    /// When the chart's figures are read, what it says about history it cannot draw, and the network panel's connection
    /// line.
    @ViewBuilder
    private var note: some View {
        readingNote
        if let caption {
            Text(verbatim: caption)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frameProbe("panel.\(model.id.rawValue).caption")
        }
        if let offline = model.offlineLine {
            Text(verbatim: offline)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frameProbe("panel.\(model.id.rawValue).offline")
        }
    }

    // MARK: Top users

    @ViewBuilder
    private var users: some View {
        if let users = model.users {
            switch users {
            case let .rows(rows, caption):
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        SystemPanelRow(row: row, caption: caption, probe: "panel.\(model.id.rawValue).row.\(index)")
                    }
                }
                .frameProbe("panel.\(model.id.rawValue).users")
                .accessibilityElement(children: .contain)
                .accessibilityLabel(SystemText.topUsersList)
            case .notRead:
                SystemSkeletonRows(label: SystemText.topUsersList)
                    .frameProbe("panel.\(model.id.rawValue).users")
            case .unavailable:
                Text(verbatim: VitalsText.unavailableShown)
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink3)
                    .frame(maxWidth: .infinity, minHeight: SystemLayout.rowHeight, alignment: .leading)
                    .topHairline()
                    .frameProbe("panel.\(model.id.rawValue).users")
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(SystemText.topUsersList)
                    .accessibilityValue(VitalsText.unavailableSpoken(nil))
            case let .sentence(sentence):
                Text(verbatim: sentence)
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, SightSpacing.space2)
                    .topHairline()
                    .frameProbe("panel.\(model.id.rawValue).users")
            }
        }
    }
}

/// The CPU panel as a button: the card, which lights to `surface-3` under the pointer and while pressed, as a tile
/// does. The panel's content is drawn over it and takes no clicks.
private struct SystemPanelButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        SystemPanelButtonBody(configuration: configuration)
    }
}

private struct SystemPanelButtonBody: View {
    let configuration: ButtonStyleConfiguration

    @State private var isHovered = false

    var body: some View {
        configuration.label
            .systemCard(fill: isHovered || configuration.isPressed ? SightColor.surface3 : SightColor.surface1)
            .contentShape(RoundedRectangle(cornerRadius: SightRadius.radiusLg, style: .continuous))
            .onHover { isHovered = $0 }
    }
}
