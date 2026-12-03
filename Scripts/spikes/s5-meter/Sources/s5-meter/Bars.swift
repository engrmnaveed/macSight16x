// SPDX-License-Identifier: Apache-2.0

import AppKit

/// A menu bar background to render over. macOS 26 and later draw the menu bar over the
/// wallpaper, so a "bar" here is a wallpaper stand-in plus the appearance the system would pick.
/// The backgrounds are not tokens: three are the A1 frame's wallpaper stand-ins (`.wall` in
/// `docs/design/handoff/sight.css`), and one is a stress case chosen for this spike.
struct Bar: Sendable {
    let id: String
    let title: String
    /// The wallpaper stand-in's gradient stops, in sRGB. The contrast table checks all of them.
    let stops: [Tokens.RGBA]
    /// Index of the stop the renders fill with: the one where the signal colors have the least
    /// contrast. Renders use one flat color so the PNGs stay small.
    let renderStop: Int
    /// Whether the system would draw this bar with the dark appearance (white template images).
    let dark: Bool

    static let light = Bar(
        id: "light",
        title: "Light bar",
        // `.sight.light.wall` stand-in.
        stops: [Tokens.RGBA(hex: 0xC6DCD9), Tokens.RGBA(hex: 0xEBE6DA), Tokens.RGBA(hex: 0xCFDAE9)],
        renderStop: 0,
        dark: false
    )
    static let dark = Bar(
        id: "dark",
        title: "Dark bar",
        // `.sight.dark.wall` stand-in.
        stops: [Tokens.RGBA(hex: 0x263F41), Tokens.RGBA(hex: 0x0F191A), Tokens.RGBA(hex: 0x1E2535)],
        renderStop: 0,
        dark: true
    )
    static let tinted = Bar(
        id: "tinted",
        title: "Tinted bar",
        // `.sight.wall.tint` stand-in; the design sets template ink to white on it.
        stops: [Tokens.RGBA(hex: 0x2B6A79), Tokens.RGBA(hex: 0x855A7B)],
        renderStop: 1,
        dark: true
    )
    static let tintedBlue = Bar(
        id: "tinted-blue",
        title: "Tinted bar, blue (stress case)",
        // Not from the design: a mid blue wallpaper, near the dark `notice` value, to show
        // what happens to a colored signal on a bar of its own hue.
        stops: [Tokens.RGBA(hex: 0x2F5FB0), Tokens.RGBA(hex: 0x3B6FC8)],
        renderStop: 1,
        dark: true
    )

    static let all = [light, dark, tinted, tintedBlue]

    /// The color the system uses for template images on this bar. Approximated by the
    /// label color of the matching appearance; the real bar also applies vibrancy.
    @MainActor
    var templateInk: Tokens.RGBA {
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        var result = Tokens.RGBA(red: dark ? 1 : 0, green: dark ? 1 : 0, blue: dark ? 1 : 0, alpha: 0.85)
        appearance?.performAsCurrentDrawingAppearance {
            if let color = NSColor.labelColor.usingColorSpace(.sRGB) {
                result = Tokens.RGBA(
                    red: Double(color.redComponent),
                    green: Double(color.greenComponent),
                    blue: Double(color.blueComponent),
                    alpha: Double(color.alphaComponent)
                )
            }
        }
        return result
    }

    /// The background color at a fraction 0...1 of the way across.
    func color(at fraction: Double) -> Tokens.RGBA {
        guard stops.count > 1 else { return stops.first ?? Tokens.RGBA(hex: 0x808080) }
        let position = min(max(fraction, 0), 1) * Double(stops.count - 1)
        let index = min(Int(position), stops.count - 2)
        let local = position - Double(index)
        let from = stops[index]
        let to = stops[index + 1]
        return Tokens.RGBA(
            red: from.red + (to.red - from.red) * local,
            green: from.green + (to.green - from.green) * local,
            blue: from.blue + (to.blue - from.blue) * local
        )
    }

    func fill(_ rect: CGRect, in context: CGContext) {
        let index = min(max(renderStop, 0), stops.count - 1)
        guard stops.indices.contains(index) else { return }
        context.setFillColor(stops[index].cgColor)
        context.fill(rect)
    }
}
