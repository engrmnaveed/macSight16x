// SPDX-License-Identifier: Apache-2.0

import AppKit

/// How the meter image is handed to the menu bar.
enum ImageMode: String, Sendable, CaseIterable {
    /// One template image: the system colors it, so the signal has no color of its own.
    case template
    /// One ordinary image: cells in the bar's label color, the signal in its status token.
    case colored
    /// Live mode only: a template image for the cells, plus a colored layer for the signal.
    /// Renders the same as `colored`, so render mode does not draw it separately.
    case hybrid
}

/// One thing in a simulated menu bar: a meter, optionally followed by value text.
struct StripItem: Sendable {
    var model: MeterModel
    var text: String?
}

/// Lays out and draws a row of meters over a bar background, the way the A1 frame's
/// "true size" strip does: 14 pt side padding and 14 pt between items in a 24 pt bar.
@MainActor
struct Strip {
    var items: [StripItem]
    var padding: CGFloat = 14 // A1 frame `.mbar`: padding 0 14px (not a token)
    var gap: CGFloat = 14 // A1 frame `.mbar`: gap 14px (not a token)
    var height: CGFloat = 24 // screen-spec A1: true size in a 24 px bar
    var meterTop: CGFloat = 4 // (24 - 16) / 2

    /// Every A1 state, then the meter with each example of value text (screen-spec A1).
    static func allStates(withText: Bool) -> [StripItem] {
        var items = MeterState.allCases.map { StripItem(model: $0.model, text: nil) }
        if withText {
            items.append(StripItem(model: MeterState.calm.model, text: "23%"))
            items.append(StripItem(model: MeterState.calm.model, text: "↓4.2"))
        }
        return items
    }

    static var valueFont: NSFont {
        // Token `stat-bar`: system font, 12 px, weight 500, tabular figures.
        NSFont.monospacedDigitSystemFont(ofSize: Tokens.statBarSize, weight: .medium)
    }

    func itemWidth(_ item: StripItem) -> CGFloat {
        var width = MeterDrawing.width(recording: item.model.recording)
        if let text = item.text {
            width += Tokens.space1 + textSize(text).width.rounded(.up)
        }
        return width
    }

    var width: CGFloat {
        let content = items.map(itemWidth).reduce(0, +)
        return padding * 2 + content + gap * CGFloat(max(items.count - 1, 0))
    }

    /// Left edge of each item, in points.
    var itemOffsets: [CGFloat] {
        var offsets: [CGFloat] = []
        var x = padding
        for item in items {
            offsets.append(x)
            x += itemWidth(item) + gap
        }
        return offsets
    }

    func draw(in context: CGContext, bar: Bar, palette: MeterPalette, options: MeterOptions, scale: CGFloat) {
        bar.fill(CGRect(x: 0, y: 0, width: width, height: height), in: context)
        for (item, x) in zip(items, itemOffsets) {
            MeterDrawing.draw(
                item.model,
                in: context,
                origin: CGPoint(x: x, y: meterTop),
                palette: palette,
                options: options,
                pixelScale: scale
            )
            if let text = item.text {
                let size = textSize(text)
                let textX = x + MeterDrawing.width(recording: item.model.recording) + Tokens.space1
                let textY = ((height - size.height) / 2).rounded()
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: Self.valueFont,
                    .foregroundColor: NSColor(cgColor: palette.ink.cgColor) ?? NSColor.labelColor,
                ]
                NSAttributedString(string: text, attributes: attributes).draw(at: CGPoint(x: textX, y: textY))
            }
        }
    }

    func render(bar: Bar, palette: MeterPalette, options: MeterOptions, scale: CGFloat) throws -> CGImage {
        try Bitmap.make(width: width, height: height, scale: scale) { context in
            draw(in: context, bar: bar, palette: palette, options: options, scale: scale)
        }
    }

    private func textSize(_ text: String) -> CGSize {
        NSAttributedString(string: text, attributes: [.font: Self.valueFont]).size()
    }
}
