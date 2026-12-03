// SPDX-License-Identifier: Apache-2.0

import CoreGraphics

/// Colors for one drawing of the meter.
struct MeterPalette: Sendable {
    /// Lit cells, the slash and the recording dot. For a template image this is black;
    /// the menu bar replaces it with its own color and keeps only the alpha.
    var ink: Tokens.RGBA
    /// Signal colors. Equal to `ink` for a template image, which cannot carry color.
    var ring: Tokens.RGBA
    var pause: Tokens.RGBA
    var octagon: Tokens.RGBA
    /// Unlit cell alpha relative to `ink`.
    var unlitAlpha: Double = Tokens.cellOffAlpha

    /// Everything in one color: what a template image can hold.
    static func monochrome(_ ink: Tokens.RGBA) -> MeterPalette {
        MeterPalette(ink: ink, ring: ink, pause: ink, octagon: ink)
    }

    /// Cells in `ink`, the signal in its status token for the given theme.
    static func colored(ink: Tokens.RGBA, dark: Bool) -> MeterPalette {
        MeterPalette(
            ink: ink,
            ring: dark ? Tokens.notice.dark : Tokens.notice.light,
            pause: dark ? Tokens.warn.dark : Tokens.warn.light,
            octagon: dark ? Tokens.danger.dark : Tokens.danger.light
        )
    }

    /// The same palette with the signal left out, for drawing cells under a separate colored layer.
    func signalCleared() -> MeterPalette {
        let clear = ink.withAlpha(0)
        return MeterPalette(ink: ink, ring: clear, pause: clear, octagon: clear, unlitAlpha: unlitAlpha)
    }

    /// Only the signal, for the colored layer that goes over a template image.
    func signalOnly() -> MeterPalette {
        MeterPalette(ink: ink.withAlpha(0), ring: ring, pause: pause, octagon: octagon, unlitAlpha: 0)
    }
}

/// Drawing choices this spike compares. `specified` is the approved design; the others are
/// alternatives proposed in the S5 report where the specified drawing did not read at true size.
struct MeterOptions: Sendable {
    enum Alignment: Sendable {
        /// The 0.5 pt inset from token `size-bar-glyph`, whatever the pixel scale.
        case specified
        /// The inset rounded down to the device pixel grid (0 at 1×, 0.5 at 2×).
        case snapped
    }

    enum PauseStyle: Sendable {
        /// Two bars exactly one cell column wide each (3 pt), with the 1 pt cell gap between.
        case specified
        /// Two 2 pt bars with a 3 pt gap: same 7 pt box, still on the pixel grid.
        case wideGap
    }

    enum HollowStyle: Sendable {
        /// A 1 pt border around each 3 pt cell.
        case specified
        /// Each paused cell as a 1 pt dash on the row's center line.
        case dash
    }

    var alignment: Alignment = .specified
    var pause: PauseStyle = .specified
    var hollow: HollowStyle = .specified

    static let specified = MeterOptions()
    static let snapped = MeterOptions(alignment: .snapped)
    static let proposed = MeterOptions(alignment: .snapped, pause: .wideGap, hollow: .dash)
}

/// Draws the 16-cell meter into a Core Graphics context whose y axis points down.
enum MeterDrawing {
    /// Width of the drawn mark in points, including the recording dot when shown.
    static func width(recording: Bool) -> CGFloat {
        let base = Tokens.barGlyph
        return recording ? base + Tokens.recordingGap + Tokens.recordingDot : base
    }

    /// Draws `model` with its top-left corner at `origin`, in a 16 pt tall box.
    /// `levels` overrides the per-cell lit level (0...1) for cross-fades; nil uses the model's.
    static func draw(
        _ model: MeterModel,
        levels: [Double]? = nil,
        in context: CGContext,
        origin: CGPoint,
        palette: MeterPalette,
        options: MeterOptions = .specified,
        pixelScale: CGFloat
    ) {
        let inset = insetFor(options.alignment, pixelScale: pixelScale)
        let gridX = origin.x + inset
        let gridY = origin.y + inset
        let pitch = Tokens.cell + Tokens.gap
        let cellLevels = levels ?? model.cellLevels

        context.saveGState()
        defer { context.restoreGState() }

        let unlit = model.protectionOff ? Tokens.offUnlitAlpha : palette.unlitAlpha
        let lit = model.protectionOff ? Tokens.offLitAlpha : 1.0

        for row in 0 ..< 4 {
            for column in 0 ..< 4 {
                if model.signal != .none, row >= 2, column >= 2 { continue }
                let rect = CGRect(
                    x: gridX + CGFloat(column) * pitch,
                    y: gridY + CGFloat(row) * pitch,
                    width: Tokens.cell,
                    height: Tokens.cell
                )
                if row == 3, model.agentsPaused, !model.protectionOff {
                    drawHollow(rect, in: context, ink: palette.ink, style: options.hollow)
                    continue
                }
                let level = cellLevels[row * 4 + column]
                let alpha = unlit + (lit - unlit) * level
                context.setFillColor(palette.ink.withAlpha(palette.ink.alpha * alpha).cgColor)
                context.fill(rect)
            }
        }

        let signalBox = CGRect(x: gridX + 2 * pitch, y: gridY + 2 * pitch, width: 2 * pitch - Tokens.gap, height: 2 * pitch - Tokens.gap)
        switch model.signal {
        case .none:
            break
        case .ring:
            drawRing(signalBox, in: context, color: palette.ring)
        case .pause:
            drawPause(signalBox, in: context, color: palette.pause, style: options.pause)
        case .octagon:
            drawOctagon(signalBox, in: context, color: palette.octagon)
        }

        if model.protectionOff {
            drawSlash(gridX: gridX, gridY: gridY, in: context, ink: palette.ink)
        }

        if model.recording {
            let side = 4 * pitch - Tokens.gap
            let dotX = gridX + side + Tokens.recordingGap
            var dotY = gridY + (side - Tokens.recordingDot) / 2
            if options.alignment == .snapped {
                dotY = floorToPixel(dotY, pixelScale)
            }
            context.setFillColor(palette.ink.cgColor)
            context.fillEllipse(in: CGRect(x: dotX, y: dotY, width: Tokens.recordingDot, height: Tokens.recordingDot))
        }
    }

    static func insetFor(_ alignment: MeterOptions.Alignment, pixelScale: CGFloat) -> CGFloat {
        switch alignment {
        case .specified: Tokens.inset
        case .snapped: floorToPixel(Tokens.inset, pixelScale)
        }
    }

    static func floorToPixel(_ value: CGFloat, _ scale: CGFloat) -> CGFloat {
        guard scale > 0 else { return value }
        return (value * scale).rounded(.down) / scale
    }

    private static func drawHollow(_ rect: CGRect, in context: CGContext, ink: Tokens.RGBA, style: MeterOptions.HollowStyle) {
        context.setFillColor(ink.cgColor)
        switch style {
        case .specified:
            let stroke = Tokens.hollowStroke
            let path = CGMutablePath()
            path.addRect(rect)
            path.addRect(rect.insetBy(dx: stroke, dy: stroke))
            context.addPath(path)
            context.fillPath(using: .evenOdd)
        case .dash:
            context.fill(CGRect(x: rect.minX, y: rect.midY - 0.5, width: rect.width, height: 1))
        }
    }

    private static func drawRing(_ box: CGRect, in context: CGContext, color: Tokens.RGBA) {
        let stroke = Tokens.ringStroke
        let path = CGMutablePath()
        path.addEllipse(in: box)
        path.addEllipse(in: box.insetBy(dx: stroke, dy: stroke))
        context.setFillColor(color.cgColor)
        context.addPath(path)
        context.fillPath(using: .evenOdd)
    }

    private static func drawPause(_ box: CGRect, in context: CGContext, color: Tokens.RGBA, style: MeterOptions.PauseStyle) {
        let bar: CGFloat = style == .specified ? Tokens.cell : 2
        context.setFillColor(color.cgColor)
        context.fill(CGRect(x: box.minX, y: box.minY, width: bar, height: box.height))
        context.fill(CGRect(x: box.maxX - bar, y: box.minY, width: bar, height: box.height))
    }

    private static func drawOctagon(_ box: CGRect, in context: CGContext, color: Tokens.RGBA) {
        let cut = Tokens.octagonCut
        let width = box.width
        let height = box.height
        let points = [
            (cut, 0), (1 - cut, 0), (1, cut), (1, 1 - cut),
            (1 - cut, 1), (cut, 1), (0, 1 - cut), (0, cut),
        ].map { CGPoint(x: box.minX + $0.0 * width, y: box.minY + $0.1 * height) }
        context.setFillColor(color.cgColor)
        context.addLines(between: points)
        context.closePath()
        context.fillPath()
    }

    private static func drawSlash(gridX: CGFloat, gridY: CGFloat, in context: CGContext, ink: Tokens.RGBA) {
        let side = 4 * (Tokens.cell + Tokens.gap) - Tokens.gap
        let length = side * Tokens.slashLengthFactor
        let thickness = Tokens.slashThickness
        context.saveGState()
        context.translateBy(x: gridX + side / 2, y: gridY + side / 2)
        // Rising to the right: in a y-down space that is a negative rotation.
        context.rotate(by: -.pi / 4)
        let rect = CGRect(x: -length / 2, y: -thickness / 2, width: length, height: thickness)
        context.setFillColor(ink.cgColor)
        context.addPath(CGPath(roundedRect: rect, cornerWidth: min(1, thickness / 2), cornerHeight: min(1, thickness / 2), transform: nil))
        context.fillPath()
        context.restoreGState()
    }
}
