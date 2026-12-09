// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// A vital's value in `stat`, or what stands in its place (A3 tiles).
///
/// Each state has its own look: a value in `ink`; "—" for a value that cannot be right in `ink-3`; a quiet word in
/// `caption` for no reading or unavailable; a block for not read yet. All take the value's line, so the layout does
/// not move when the state changes.
struct VitalStatValue: View {
    let readout: VitalReadout

    var body: some View {
        Group {
            switch readout.shown {
            case let .text(text):
                Text(verbatim: text)
                    .sightType(.stat)
                    .foregroundStyle(SightColor.ink)
            case let .quantity(quantity):
                Text(VitalValueText.quantity(quantity, number: .stat, unit: .micro))
                    .lineHeight(.exact(points: TypeStyle.stat.lineHeight))
            case .invalid:
                Text(verbatim: SightFormatter.placeholder)
                    .sightType(.stat)
                    .foregroundStyle(SightColor.ink3)
            case let .word(word):
                Text(verbatim: word)
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink3)
            case .placeholderBlock:
                PlaceholderBlock()
            }
        }
        .lineLimit(1)
        .frame(height: TypeStyle.stat.lineHeight, alignment: .leading)
    }
}

/// One rate of the network tile: an arrow, the number in `body-strong` and the unit in `micro` (A3). States
/// without a value keep the arrow and put their word, in `micro`, or block after it.
struct VitalRateLine: View {
    /// Which way the data goes. The arrow is drawn, never read: the tile's VoiceOver value names the direction.
    enum Direction {
        case received
        case sent

        var arrow: String {
            switch self {
            case .received: "\u{2193}"
            case .sent: "\u{2191}"
            }
        }
    }

    let direction: Direction
    let readout: VitalReadout

    var body: some View {
        HStack(spacing: 0) {
            switch readout.shown {
            case let .quantity(quantity):
                Text(VitalValueText.quantity(quantity, number: .bodyStrong, unit: .micro, prefix: arrowPrefix))
            case let .text(text):
                Text(VitalValueText.run(arrowPrefix + text, .bodyStrong, SightColor.ink))
            case .invalid:
                Text(VitalValueText.run(arrowPrefix + SightFormatter.placeholder, .bodyStrong, SightColor.ink))
            case let .word(word):
                // In the style of the line's unit, so "↓ No reading" fits the narrowest tile (TileFitTests).
                Text(
                    VitalValueText.run(arrowPrefix, .bodyStrong, SightColor.ink)
                        + VitalValueText.run(word, .micro, SightColor.ink3)
                )
            case .placeholderBlock:
                Text(VitalValueText.run(arrowPrefix, .bodyStrong, SightColor.ink))
                PlaceholderBlock()
            }
        }
        .lineHeight(.exact(points: GlanceLayout.networkLineHeight))
        .lineLimit(1)
        .frame(height: GlanceLayout.networkLineHeight, alignment: .leading)
    }

    private var arrowPrefix: String {
        direction.arrow + " "
    }
}

/// Text made of runs in different type styles, as the frames set a number and its unit.
enum VitalValueText {
    /// A run of text in a type style and color, with tabular figures.
    static func run(_ text: String, _ style: TypeStyle, _ color: Color) -> AttributedString {
        var run = AttributedString(text)
        run.font = style.font.monospacedDigit()
        run.foregroundColor = color
        return run
    }

    /// A number in one style followed by its unit in another: "4.2 MB/s" as "4.2 " in `number`, "MB/s" in `unit`.
    static func quantity(
        _ quantity: SightFormatter.Quantity,
        number: TypeStyle,
        unit: TypeStyle,
        prefix: String = ""
    ) -> AttributedString {
        run(prefix + quantity.number + " ", number, SightColor.ink) + run(quantity.unit, unit, SightColor.ink3)
    }
}

/// The block drawn in a value's place before anything has been read: F1's skeleton, in `surface-3`.
struct PlaceholderBlock: View {
    var body: some View {
        RoundedRectangle(cornerRadius: SightRadius.radiusSm, style: .continuous)
            .fill(SightColor.surface3)
            .frame(width: GlanceLayout.placeholderBlock.width, height: GlanceLayout.placeholderBlock.height)
    }
}
