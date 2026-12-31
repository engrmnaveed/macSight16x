// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

// Sampling a render against the color tokens, for the fill tests of each view (docs/engineering/views.md §5.1).

/// A token's value in a theme, as RGBA.
func rgba(_ token: ColorToken, _ scheme: ColorScheme) -> [Int] {
    let color = scheme == .dark ? token.dark : token.light
    return [Int((color.rgb >> 16) & 0xFF), Int((color.rgb >> 8) & 0xFF), Int(color.rgb & 0xFF), Int(color.alpha)]
}

/// A translucent token over an opaque one, as an opaque color.
func over(_ top: ColorToken, _ bottom: ColorToken, _ scheme: ColorScheme) -> [Int] {
    let (front, back) = (rgba(top, scheme), rgba(bottom, scheme))
    let alpha = Double(front[3]) / 255
    return (0 ..< 3).map { Int((Double(front[$0]) * alpha + Double(back[$0]) * (1 - alpha)).rounded()) } + [255]
}

/// A token drawn over another with a coverage from 0 to 1, as antialiasing blends an edge pixel.
func mix(_ top: ColorToken, _ bottom: ColorToken, coverage: Double, _ scheme: ColorScheme) -> [Int] {
    let (front, back) = (over(top, bottom, scheme), rgba(bottom, scheme))
    return (0 ..< 3).map { Int((Double(front[$0]) * coverage + Double(back[$0]) * (1 - coverage)).rounded()) }
        + [255]
}

/// Expects the pixel at a column and row to be a color, within 2 of 255 on every channel.
func expectPixel(
    _ pixels: Pixels,
    column: Int,
    row: Int,
    _ expected: [Int],
    _ what: String,
    sourceLocation: SourceLocation = #_sourceLocation
) {
    let actual = pixels[column, row] ?? []
    let close = actual.count == 4 && zip(actual, expected).allSatisfy { abs($0 - $1) <= 2 }
    #expect(
        close,
        "\(what) at pixel (\(column), \(row)) is \(actual), expected \(expected)",
        sourceLocation: sourceLocation
    )
}

/// Expects the pixel at a point, at 2×, to be a color, within 2 of 255 on every channel.
func expectFill(
    _ pixels: Pixels,
    at point: CGPoint,
    _ expected: [Int],
    _ what: String,
    sourceLocation: SourceLocation = #_sourceLocation
) {
    // Points to pixels at 2×; the point is chosen at a pixel's corner, so this is the pixel below and right.
    let actual = pixels[Int(point.x * 2), Int(point.y * 2)] ?? []
    let close = actual.count == 4 && zip(actual, expected).allSatisfy { abs($0 - $1) <= 2 }
    #expect(close, "\(what) at \(point) is \(actual), the token is \(expected)", sourceLocation: sourceLocation)
}

extension Pixels {
    /// How many pixels of a rectangle (in points, at 2×) are a color, within a tolerance on red, green and blue. What
    /// of the rectangle is past the image's edge is not counted.
    ///
    /// Equal pixels are counted first, and then each color that is there is judged once. The tests ask this of whole
    /// pages, for one color after another, and in a debug build, which is how tests run, judging every pixel by itself
    /// took a third of the time of all of this package's tests.
    func count(in rect: CGRect, of color: [Int], tolerance: Int = 2) -> Int {
        let rows = max(0, Int(rect.minY * 2)) ..< min(height, Int(rect.maxY * 2))
        let columns = max(0, Int(rect.minX * 2)) ..< min(width, Int(rect.maxX * 2))
        var counts: [UInt32: Int] = [:]
        bytes.withUnsafeBytes { bytes in
            let pixels = bytes.bindMemory(to: UInt32.self)
            for row in rows {
                var start = row * width + columns.lowerBound
                let end = row * width + columns.upperBound
                while start < end {
                    let pixel = pixels[start]
                    var next = start + 1
                    while next < end, pixels[next] == pixel {
                        next += 1
                    }
                    counts[pixel, default: 0] += next - start
                    start = next
                }
            }
        }
        return counts.reduce(0) { sum, found in
            let isColor = withUnsafeBytes(of: found.key) { channels in
                (0 ..< 3).allSatisfy { abs(Int(channels[$0]) - color[$0]) <= tolerance }
            }
            return isColor ? sum + found.value : sum
        }
    }
}

/// The pixel in a rectangle (in points) farthest from a background color, at 2×.
func mostInked(_ pixels: Pixels, in rect: CGRect, background: [Int]) -> (column: Int, row: Int) {
    let distance = { (column: Int, row: Int) -> Int in
        let pixel = pixels[column, row] ?? background
        return zip(pixel.prefix(3), background).map { ($0 - $1) * ($0 - $1) }.reduce(0, +)
    }
    let rows = Int(rect.minY * 2) ..< Int(rect.maxY * 2)
    let columns = Int(rect.minX * 2) ..< Int(rect.maxX * 2)
    let positions = rows.flatMap { row in columns.map { (column: $0, row: row) } }
    return positions.max { distance($0.column, $0.row) < distance($1.column, $1.row) } ?? (0, 0)
}
