// SPDX-License-Identifier: Apache-2.0

import AppKit

/// `render`: PNGs of every A1 state at 1× and 2× over light, dark and tinted bars, an
/// enlarged pixel sheet per bar, the proposed alternatives, and a contrast table.
@MainActor
enum RenderCommand {
    static func run(_ arguments: Arguments) throws {
        let out = URL(fileURLWithPath: arguments.value("--out") ?? "renders", isDirectory: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        var written: [(String, Int)] = []

        func write(_ image: CGImage, _ name: String, scale: CGFloat) throws {
            let url = out.appendingPathComponent(name)
            try Bitmap.writePNG(image, to: url, scale: scale)
            let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
            written.append((name, size))
        }

        for bar in Bar.all {
            // True size: template image on top, colored image below, at 1× and 2×.
            let strip = Strip(items: Strip.allStates(withText: true))
            for scale in [1, 2] as [CGFloat] {
                let rows = try [ImageMode.template, .colored].map { mode in
                    try strip.render(bar: bar, palette: palette(mode, bar: bar), options: .specified, scale: scale)
                }
                try write(Bitmap.stack(rows, gap: Int(4 * scale)), fileName("bar-\(bar.id)", scale), scale: scale)
            }

            // Enlarged: each device pixel as a block, 1× by 6 and 2× by 3 so both show at the same size.
            // The blue stress case is about color only, which the true-size render shows.
            guard bar.id != Bar.tintedBlue.id else { continue }
            try write(pixelSheet(bar: bar, rows: [
                (.template, .specified, 1), (.template, .specified, 2),
                (.colored, .specified, 1), (.colored, .specified, 2),
            ]), "pixels-\(bar.id).png", scale: 1)
        }

        // The alternatives proposed in the report, against the specified drawing.
        let compared = [MeterState.held, .paused, .recording, .stopped, .review].map {
            StripItem(model: $0.model, text: nil)
        }
        for bar in [Bar.light, Bar.dark] {
            let strip = Strip(items: compared)
            // At 2× the specified inset is already on the device grid, so snapping changes nothing there.
            let variants: [CGFloat: [MeterOptions]] = [1: [.specified, .snapped, .proposed], 2: [.specified, .proposed]]
            for scale in [1, 2] as [CGFloat] {
                let rows = try (variants[scale] ?? []).map { options in
                    try strip.render(bar: bar, palette: palette(.template, bar: bar), options: options, scale: scale)
                }
                try write(Bitmap.stack(rows, gap: Int(4 * scale)), fileName("proposed-\(bar.id)", scale), scale: scale)
            }
            try write(pixelSheet(bar: bar, items: compared, rows: [
                (.template, .specified, 1), (.template, .snapped, 1), (.template, .proposed, 1),
                (.template, .specified, 2), (.template, .proposed, 2),
            ]), "proposed-pixels-\(bar.id).png", scale: 1)
        }

        print("Wrote \(written.count) files to \(out.lastPathComponent)/:")
        for (name, size) in written {
            print("  \(name)  \(size) bytes")
        }
        print("Total \(written.map(\.1).reduce(0, +)) bytes")
        print()
        printContrast()
    }

    static func palette(_ mode: ImageMode, bar: Bar) -> MeterPalette {
        switch mode {
        case .template: .monochrome(bar.templateInk)
        case .colored, .hybrid: .colored(ink: bar.templateInk, dark: bar.dark)
        }
    }

    private static func fileName(_ base: String, _ scale: CGFloat) -> String {
        scale == 1 ? "\(base).png" : "\(base)@\(Int(scale))x.png"
    }

    /// Meters only, 20 pt tall, enlarged so one point is 6 blocks wide at either scale.
    private static func pixelSheet(
        bar: Bar,
        items: [StripItem] = Strip.allStates(withText: false),
        rows: [(ImageMode, MeterOptions, CGFloat)]
    ) throws -> CGImage {
        let strip = Strip(items: items, padding: 4, gap: 8, height: 20, meterTop: 2)
        let images = try rows.map { mode, options, scale in
            let image = try strip.render(bar: bar, palette: palette(mode, bar: bar), options: options, scale: scale)
            return try Bitmap.enlarge(image, by: Int(6 / scale))
        }
        return try Bitmap.stack(images, gap: 8)
    }

    // MARK: Contrast

    /// WCAG contrast of each mark color against each bar, at the worst point of the bar's
    /// gradient. Non-text graphics need 3:1 (WCAG 1.4.11).
    private static func printContrast() {
        print("Contrast against the bar, worst point of each gradient (WCAG; graphics need 3:1)")
        print()
        print("| Bar | Template cells | Ring (`notice`) | Pause (`warn`) | Octagon (`danger`) | Pause against template cells |")
        print("|---|---|---|---|---|---|")
        for bar in Bar.all {
            let samples = (0 ... 32).map { bar.color(at: Double($0) / 32) }
            let ink = bar.templateInk
            let theme: (Tokens.ThemeColor) -> Tokens.RGBA = { bar.dark ? $0.dark : $0.light }
            func worst(_ color: Tokens.RGBA) -> Double {
                samples.map { Contrast.ratio(Contrast.over(color, $0), $0) }.min() ?? 0
            }
            let inkOverMiddle = Contrast.over(ink, bar.color(at: 0.5))
            let pauseAgainstCells = Contrast.ratio(theme(Tokens.warn), inkOverMiddle)
            let cells = [worst(ink), worst(theme(Tokens.notice)), worst(theme(Tokens.warn)), worst(theme(Tokens.danger)), pauseAgainstCells]
                .map { String(format: "%.1f:1", $0) }
            print("| \(bar.title) | " + cells.joined(separator: " | ") + " |")
        }
        print()
        for bar in [Bar.light, Bar.dark] {
            let ink = bar.templateInk
            print(String(
                format: "Template ink approximated for the %@: sRGB %.2f %.2f %.2f, alpha %.2f (label color of that appearance)",
                bar.title.lowercased(), ink.red, ink.green, ink.blue, ink.alpha
            ))
        }
    }
}

/// WCAG 2 relative luminance and contrast.
enum Contrast {
    static func over(_ top: Tokens.RGBA, _ bottom: Tokens.RGBA) -> Tokens.RGBA {
        let alpha = top.alpha
        return Tokens.RGBA(
            red: top.red * alpha + bottom.red * (1 - alpha),
            green: top.green * alpha + bottom.green * (1 - alpha),
            blue: top.blue * alpha + bottom.blue * (1 - alpha)
        )
    }

    static func luminance(_ color: Tokens.RGBA) -> Double {
        func linear(_ channel: Double) -> Double {
            channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(color.red) + 0.7152 * linear(color.green) + 0.0722 * linear(color.blue)
    }

    static func ratio(_ first: Tokens.RGBA, _ second: Tokens.RGBA) -> Double {
        let lighter = max(luminance(first), luminance(second))
        let darker = min(luminance(first), luminance(second))
        return (lighter + 0.05) / (darker + 0.05)
    }
}
