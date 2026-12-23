// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The widest text each tile can show fits the narrowest tile, so a number or unit is never cut with an ellipsis.
/// A later change of font, padding or wording that breaks this fails here instead of on screen.
@MainActor
struct TileFitTests {
    /// The narrowest tile's room for text: 87 pt, less the 1 pt line and 8 pt each side.
    static let room: CGFloat = 70

    private func width(_ view: some View) -> CGFloat {
        let renderer = HostedProcess.renderer(of: view.fixedSize().modifier(FixedRendering(scheme: .light)))
        renderer.scale = 1
        return CGFloat(renderer.cgImage?.width ?? .max)
    }

    private func readout(_ shown: VitalReadout.Shown) -> VitalReadout {
        VitalReadout(shown: shown, spoken: "")
    }

    /// A share is never above 100% (`VitalReadoutTests`), so "100%" is the widest.
    @Test func `the widest share fits`() {
        #expect(width(VitalStatValue(readout: readout(.text("100%")))) <= Self.room)
    }

    @Test func `words and the dash fit`() {
        for word in [VitalsText.unavailableShown, VitalsText.noReadingShown] {
            #expect(width(VitalStatValue(readout: readout(.word(word)))) <= Self.room, "\(word)")
        }
        #expect(width(VitalStatValue(readout: readout(.invalid))) <= Self.room)
        #expect(width(VitalStatValue(readout: readout(.placeholderBlock))) <= Self.room)
    }

    /// The largest number of every unit, in the compact form tiles use, on both network lines.
    @Test(arguments: [0, 999, 999_000, 999_000_000, 999e9, 999e12, 999e15, 9.2e18] as [Double])
    func `the widest rate of every unit fits, received and sent`(bytesPerSecond: Double) throws {
        let quantity = try #require(GlanceSamples.formatter.compactByteRateQuantity(bytesPerSecond: bytesPerSecond))
        for direction in [VitalRateLine.Direction.received, .sent] {
            let line = VitalRateLine(direction: direction, readout: readout(.quantity(quantity)))
            #expect(width(line) <= Self.room, "\(direction.arrow) \(quantity.text)")
        }
        let word = VitalRateLine(direction: .received, readout: readout(.word(VitalsText.noReadingShown)))
        #expect(width(word) <= Self.room)
    }

    @Test(arguments: [999_000_000_000, 999_000_000_000_000, 999_000_000_000_000_000] as [Int64])
    func `the widest free space fits`(bytes: Int64) throws {
        let quantity = try #require(GlanceSamples.formatter.byteSizeQuantity(bytes))
        #expect(width(VitalStatValue(readout: readout(.quantity(quantity)))) <= Self.room, "\(quantity.text)")
    }

    @Test func `every label fits`() {
        for kind in GlanceVitalsTile.Kind.allCases {
            #expect(width(Text(verbatim: kind.label).sightType(.micro)) <= Self.room, "\(kind.label)")
        }
    }
}
