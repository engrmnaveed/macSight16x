// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// The vitals along the bottom of the Now page (B1): a tile each in equal columns under one hairline, with a hairline
/// between them. They are Glance's tiles, laid out for the window. The frame's fifth, the CPU's temperature, is not
/// drawn: macOS does not say which of its sensors is the CPU's.
struct NowVitalsView: View {
    let tiles: [GlanceVitalsTile]
    let window: DateInterval

    var body: some View {
        VStack(spacing: 0) {
            HairlineDivider()
                .frameProbe("vitals.line")
            HStack(spacing: 0) {
                ForEach(Array(tiles.enumerated()), id: \.element.id) { place, tile in
                    NowVitalsTileView(tile: tile, place: place, isLast: place == tiles.count - 1, window: window)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, NowLayout.vitalsTop)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(NowText.vitals)
        .frameProbe("vitals")
    }
}

/// One vital (B1): its label in `micro` over its value, both at the bottom of the row, and a line of the last minute
/// at the trailing edge. The line gives way where the value needs its room. One element for VoiceOver, read as in
/// Glance, and no button.
struct NowVitalsTileView: View {
    let tile: GlanceVitalsTile
    let place: Int
    let isLast: Bool
    let window: DateInterval

    @Environment(\.sightFormatter) private var formatter

    var body: some View {
        let spoken = tile.accessibility(in: window, formatter: formatter)
        HStack(alignment: .bottom, spacing: NowLayout.tileGap) {
            words
                .layoutPriority(1)
            Sparkline(tile.content.drawnMetrics, window: window, scale: tile.scale(in: window))
                .frame(maxWidth: NowLayout.sparkline.width)
                .frame(height: NowLayout.sparkline.height)
                .frameProbe("tile.\(place).sparkline")
                .padding(.bottom, NowLayout.sparklineBottom)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.leading, place == 0 ? 0 : HairlineDivider.width + NowLayout.tilePadding)
        .padding(.trailing, isLast ? 0 : NowLayout.tilePadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .overlay(alignment: .leading) {
            if place > 0 {
                HairlineDivider(.vertical)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken.label)
        .accessibilityValue(spoken.value)
        .helpTag(tile.help(in: window, formatter: formatter))
        .frameProbe("tile.\(place)")
    }

    private var words: some View {
        let readouts = tile.readouts(in: window, formatter: formatter)
        return VStack(alignment: .leading, spacing: NowLayout.lineGap) {
            Text(verbatim: tile.kind.label)
                .sightType(.micro)
                .foregroundStyle(SightColor.ink3)
                .lineLimit(1)
                .frameProbe("tile.\(place).label")
            switch tile.content {
            case .single, .valueWithLine:
                if let readout = readouts.first {
                    VitalStatValue(readout: readout)
                        .frameProbe("tile.\(place).value")
                }
            case .receivedAndSent:
                if readouts.count == 2 {
                    VStack(alignment: .leading, spacing: 0) {
                        VitalRateLine(direction: .received, readout: readouts[0])
                            .frameProbe("tile.\(place).received")
                        VitalRateLine(direction: .sent, readout: readouts[1])
                            .frameProbe("tile.\(place).sent")
                    }
                }
            }
        }
    }
}
