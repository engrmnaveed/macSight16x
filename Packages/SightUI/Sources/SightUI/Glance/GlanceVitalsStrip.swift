// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// The vitals strip of Glance (A3 §2): up to four tiles in equal columns on `surface-1`, a hairline between them.
/// Fewer tiles share the width: there is no empty column.
///
/// A tile is a button only when there is somewhere for it to go: `GlanceTileActions` names the tiles that open their
/// dropdown in Glance's place (`MetricDropdownView`, M1-12). Any other tile is one VoiceOver element that reads its
/// label, then its value and trend.
///
/// As the strip appears, the keyboard's focus goes to the tile whose dropdown was just left, or to the first tile that
/// is a button, where the system lets a button have it (full keyboard access). VoiceOver goes back to the tile left.
public struct GlanceVitalsStrip: View {
    private let tiles: [GlanceVitalsTile]
    private let window: DateInterval
    private let actions: GlanceTileActions?
    @FocusState private var focusedTile: GlanceVitalsTile.Kind?
    @AccessibilityFocusState private var readTile: GlanceVitalsTile.Kind?

    /// Makes a strip of up to four tiles whose sparklines cover a window. Without `actions` no tile is a button.
    public init(
        tiles: [GlanceVitalsTile],
        window: DateInterval,
        actions: GlanceTileActions? = nil
    ) {
        self.tiles = Array(tiles.prefix(GlanceVitalsModel.maximumTiles))
        self.window = window
        self.actions = actions
    }

    public var body: some View {
        HStack(spacing: 0) {
            ForEach(tiles.indices, id: \.self) { index in
                let tile = tiles[index]
                GlanceVitalsTileView(
                    tile: tile,
                    index: index,
                    window: window,
                    action: actions?.action(for: tile.kind)
                )
                .focused($focusedTile, equals: tile.kind)
                .readingFocus($readTile, equals: tile.kind)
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
        .onAppear {
            focusedTile = actions?.focused(among: tiles)
            readTile = actions?.returnedTo(among: tiles)
        }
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
        // A source that has not answered or cannot read draws no line (`VitalMetric.lines(in:)`); its room stays.
        let drawn = tile.content.drawnMetrics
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

extension GlanceVitalsTileView {
    /// What the system draws a tile's focus ring around, outside it: the tile less 4 on each side.
    ///
    /// The strip stands in a scroll view that is exactly as high as the tiles, and against Glance's edge, and both cut
    /// what is drawn past them. Around the whole tile the ring would lose its top, its bottom and an outer side.
    static var focusShape: some InsettableShape {
        Rectangle().inset(by: SightSpacing.space1)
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
            .contentShape(.focusEffect, GlanceVitalsTileView.focusShape)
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
