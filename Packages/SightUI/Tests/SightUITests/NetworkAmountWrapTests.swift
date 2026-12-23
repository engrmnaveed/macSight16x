// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// Where the words of an amount break when they are wider than what they are drawn in (views.md §15.3): before
/// "sent" or after "At least", and never between a number and its unit, which are one thing to read.
@MainActor
struct NetworkAmountWrapTests {
    nonisolated static let units = [
        "1 byte", "999 bytes", "9.9 KB", "999 KB", "9.9 MB", "999 MB", "9.9 GB", "999 GB", "999 TB", "999 PB", "999 EB",
    ]

    /// The width of words as an amount that may be short of the whole is drawn, on one line.
    private func width(_ text: String) -> CGFloat {
        NetworkFitTests.width(of: Text(verbatim: text).sightType(.caption))
    }

    /// The widest amount of each unit, in the column and in less room than it has, which breaks every one of them. The
    /// last line is told by its width: "sent", "999 KB sent", or, had the number lost its unit, "KB sent".
    @Test(arguments: units)
    func `a number and its unit are never on two lines`(unit: String) throws {
        let amount = NetworkAmount(kind: .atLeast, text: "At least \(unit) sent")
        let name = try #require(unit.split(separator: " ").last)
        for room in [NetworkLayout.dataColumn, 100, 90] {
            let cell = NetworkAmountCell(amount: amount, place: 0).frame(width: room)
                .padding(8).background(SightColor.surface1)
            let data = try #require(WindowCheck.rects(of: cell)["row.0.data"])
            let whole = width(amount.text)
            #expect(abs(data.height - (whole <= room ? 14 : 28)) <= 0.5, "\(amount.text) in \(room): \(data)")
            guard whole > room else { continue }
            let pixels = try WindowCheck.pixels(of: cell, scheme: .light)
            let last = try #require(NetworkTextCheck.inkSpan(
                pixels, in: NetworkTextCheck.bands(of: data, lineHeight: 14).last, background: rgba(.surface1, .light)
            ))
            let drawn = last.last - last.first
            let allowed = ["sent", "\(unit) sent"].map(width)
            #expect(allowed.contains { abs($0 - drawn) <= 2 }, "\(amount.text) in \(room) ends with \(drawn)")
            #expect(abs(width("\(name) sent") - drawn) > 4, "\(amount.text) in \(room) parts \(unit)")
        }
    }

    /// Only what is drawn holds them together: the words keep their plain space, as every other reader of them has it.
    @Test func `the space between a number and its unit is held where it is drawn alone`() {
        #expect(NetworkAmountCell.held("At least 999 bytes sent") == "At least 999\u{A0}bytes sent")
        #expect(NetworkAmountCell.held("9.9 KB") == "9.9\u{A0}KB")
        for words in ["Nothing sent yet", "Not known", ""] {
            #expect(NetworkAmountCell.held(words) == words)
        }
        #expect(NetworkSamples.atLeast("180 KB sent").text == "At least 180 KB sent")
    }
}
