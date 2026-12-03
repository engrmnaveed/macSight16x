// SPDX-License-Identifier: Apache-2.0

import AppKit

/// The image parts a status item style is made of.
enum ImagePart: String, Sendable {
    /// Everything in one template image.
    case template
    /// Everything in one ordinary image: cells in the label color, the signal in color.
    case colored
    /// The cells only, as a template image (hybrid style).
    case templateCells
    /// The signal only, in color (hybrid style).
    case coloredSignal

    var isTemplate: Bool {
        self == .template || self == .templateCells
    }
}

/// Makes the NSImage a status item shows. The image draws itself on demand, at whatever
/// scale and appearance AppKit asks for, so one image serves 1× and 2× displays.
enum MeterImage {
    static func make(
        _ model: MeterModel,
        levels: [Double],
        part: ImagePart,
        options: MeterOptions,
        counter: DrawCounter
    ) -> NSImage {
        let size = NSSize(width: MeterDrawing.width(recording: model.recording), height: Tokens.barGlyph)
        let image = NSImage(size: size, flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let scale = abs(context.userSpaceToDeviceSpaceTransform.a)
            let appearance = NSAppearance.currentDrawing()
            let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            counter.record(appearance: appearance.name.rawValue, scale: scale)
            let black = Tokens.RGBA(red: 0, green: 0, blue: 0)
            let palette: MeterPalette = switch part {
            case .template: .monochrome(black)
            case .colored: .colored(ink: labelInk(), dark: dark)
            case .templateCells: MeterPalette.monochrome(black).signalCleared()
            case .coloredSignal: MeterPalette.colored(ink: labelInk(), dark: dark).signalOnly()
            }
            MeterDrawing.draw(model, levels: levels, in: context, origin: .zero, palette: palette, options: options, pixelScale: scale)
            return true
        }
        image.isTemplate = part.isTemplate
        return image
    }

    /// The label color as the current drawing appearance resolves it.
    static func labelInk() -> Tokens.RGBA {
        guard let color = NSColor.labelColor.usingColorSpace(.sRGB) else {
            return Tokens.RGBA(red: 0, green: 0, blue: 0, alpha: 0.85)
        }
        return Tokens.RGBA(
            red: Double(color.redComponent),
            green: Double(color.greenComponent),
            blue: Double(color.blueComponent),
            alpha: Double(color.alphaComponent)
        )
    }
}
