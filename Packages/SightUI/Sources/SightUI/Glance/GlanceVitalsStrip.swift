// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// The vitals strip of Glance (A3 §2): four equal tiles on `surface-1`, a hairline between them.
///
/// A tile is a button only when there is somewhere for it to go: the metric dropdowns arrive with M1-12. Until then
/// a tile is one VoiceOver element that reads its label, then its value and trend.
public struct GlanceVitalsStrip: View {
    private let tiles: [GlanceVitalsTile]
    private let window: DateInterval
    private let onSelect: (@MainActor (GlanceVitalsTile.Kind) -> Void)?

    /// Makes a strip of up to four tiles whose sparklines cover a window. With `onSelect`, each tile is a button.
    public init(
        tiles: [GlanceVitalsTile],
        window: DateInterval,
        onSelect: (@MainActor (GlanceVitalsTile.Kind) -> Void)? = nil
    ) {
        self.tiles = Array(tiles.prefix(GlanceVitalsModel.maximumTiles))
        self.window = window
        self.onSelect = onSelect
    }

    public var body: some View {
        HStack(spacing: 0) {
            ForEach(0 ..< GlanceVitalsModel.maximumTiles, id: \.self) { index in
                column(index)
                    .frame(maxWidth: .infinity)
                    .frame(height: GlanceLayout.stripHeight, alignment: .top)
                    .padding(.leading, index == 0 ? 0 : HairlineDivider.width)
                    .overlay(alignment: .leading) {
                        if index > 0 {
                            HairlineDivider(.vertical)
                        }
                    }
                    .frameProbe("tile.\(index)")
            }
        }
        .frame(height: GlanceLayout.stripHeight)
        .background(SightColor.surface1)
    }

    /// The tile in a column, or nothing when there are fewer tiles than columns: the columns stay equal.
    @ViewBuilder
    private func column(_ index: Int) -> some View {
        if index < tiles.count {
            let tile = tiles[index]
            GlanceVitalsTileView(tile: tile, index: index, window: window, action: action(for: tile.kind))
        } else {
            Color.clear
        }
    }

    private func action(for kind: GlanceVitalsTile.Kind) -> (@MainActor () -> Void)? {
        guard let onSelect else { return nil }
        return { onSelect(kind) }
    }
}

/// One tile: a `micro` label, the value and a sparkline of the window (A3 §2).
struct GlanceVitalsTileView: View {
    let tile: GlanceVitalsTile
    let index: Int
    let window: DateInterval
    let action: (@MainActor () -> Void)?

    @Environment(\.sightFormatter) private var formatter

    var body: some View {
        let accessibility = tile.accessibility(in: window, formatter: formatter)
        let help = tile.help(in: window, formatter: formatter)
        if let action {
            Button(action: action) { content }
                .buttonStyle(VitalsTileButtonStyle())
                .accessibilityLabel(accessibility.label)
                .accessibilityValue(accessibility.value)
                .helpTag(help)
        } else {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(accessibility.label)
                .accessibilityValue(accessibility.value)
                .helpTag(help)
        }
    }

    private var content: some View {
        let readouts = tile.readouts(in: window, formatter: formatter)
        let scale = tile.scale(in: window)
        // Nothing to draw for a source that has not answered or cannot read; the line's room stays.
        let drawn = tile.drawsLine ? tile.content.drawnMetrics.map(\.series) : []
        return VStack(alignment: .leading, spacing: SightSpacing.space0_5) {
            Text(verbatim: tile.kind.label)
                .sightType(.micro)
                .foregroundStyle(SightColor.ink3)
                .lineLimit(1)
                .frameProbe("tile.\(index).label")
            switch tile.content {
            case .single, .valueWithLine:
                if let readout = readouts.first {
                    VitalStatValue(readout: readout)
                        .frameProbe("tile.\(index).value")
                }
                Sparkline(drawn, window: window, scale: scale)
                    .frame(height: GlanceLayout.sparklineHeight)
                    .frameProbe("tile.\(index).sparkline")
            case .receivedAndSent:
                if readouts.count == 2 {
                    // One block: the two rates touch, so the tile's content fills the strip exactly.
                    VStack(alignment: .leading, spacing: 0) {
                        VitalRateLine(direction: .received, readout: readouts[0])
                            .frameProbe("tile.\(index).received")
                        VitalRateLine(direction: .sent, readout: readouts[1])
                            .frameProbe("tile.\(index).sent")
                    }
                }
                Sparkline(drawn, window: window, scale: scale)
                    .frame(height: GlanceLayout.networkSparklineHeight)
                    .frameProbe("tile.\(index).sparkline")
            }
        }
        .padding(SightSpacing.space2)
        .frame(maxWidth: .infinity, minHeight: GlanceLayout.stripHeight, alignment: .topLeading)
        .contentShape(Rectangle())
    }
}

/// A tile as a button: `surface-3` under the pointer or while pressed, as the frame's hover.
private struct VitalsTileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        VitalsTileButtonBody(configuration: configuration)
    }
}

private struct VitalsTileButtonBody: View {
    let configuration: ButtonStyleConfiguration
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .background(isHovered || configuration.isPressed ? SightColor.surface3 : .clear)
            .onHover { isHovered = $0 }
    }
}

extension View {
    /// A help tag, only when there is something to say.
    @ViewBuilder
    func helpTag(_ text: String?) -> some View {
        if let text {
            help(text)
        } else {
            self
        }
    }
}
