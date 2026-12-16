// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The weight a status word is drawn at, read from the ink it leaves and not from a reference image: a status in a
/// status color is at weight 600 (B9: `font-weight: 600`) and a neutral one regular. The cell is drawn beside two
/// controls, the same word at each weight, in the same process, and is held to the one it should match.
@MainActor
struct NetworkWeightTests {
    /// The number of pixels in a probed part that are not the background, in a light render at 2×.
    private func ink(of content: some View, probe: String) throws -> Int {
        let view = content.padding(6).background(SightColor.surface1)
        let rect = try #require(WindowCheck.rects(of: view)[probe], "\(probe)")
        let pixels = try WindowCheck.pixels(of: view, scheme: .light)
        let background = rgba(.surface1, .light)
        return (Int(rect.minY * 2) ..< Int(rect.maxY * 2)).reduce(0) { total, row in
            total + (Int(rect.minX * 2) ..< Int(rect.maxX * 2)).count { column in
                let pixel = pixels[column, row] ?? background
                return zip(pixel.prefix(3), background).contains { abs($0 - $1) > 60 }
            }
        }
    }

    private func control(_ word: String, weight: TypeStyle.Weight, ink: Color) -> some View {
        Text(verbatim: word)
            .networkType(.caption, weight: weight)
            .foregroundStyle(ink)
            .fixedSize()
            .frameProbe("control")
    }

    @Test(arguments: [
        (NetworkStatus.stopped, "Stopped"), (.stoppedByYou, "Stopped by you"), (.new, "New"), (.held, "Held"),
        (.inScope, "In scope"), (.allowed, "Allowed"), (.seenOnly, "Seen only"),
    ])
    func `a status word is drawn at the weight of its status`(status: NetworkStatus, word: String) throws {
        let cell = NetworkStatusCell(status: status, text: word, place: 0).fixedSize()
        let drawn = try ink(of: cell, probe: "row.0.word")
        let strong = try ink(of: control(word, weight: .semibold, ink: status.ink), probe: "control")
        let regular = try ink(of: control(word, weight: .regular, ink: status.ink), probe: "control")
        #expect(Double(strong) > Double(regular) * 1.05, "weight 600 leaves more ink: \(strong) against \(regular)")
        let expected = status.isNotable ? strong : regular
        let other = status.isNotable ? regular : strong
        #expect(abs(drawn - expected) < abs(drawn - other), "\(word) drawn \(drawn), 600 \(strong), 400 \(regular)")
        #expect(abs(Double(drawn - expected)) <= Double(expected) * 0.03, "\(word) matches its weight")
    }
}
