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
