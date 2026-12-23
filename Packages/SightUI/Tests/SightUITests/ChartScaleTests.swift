// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// A chart's top in binary units (M1-12's first chart point, carried to M1-13). Memory is written in units of 1,024,
/// so a top that reaches 1,000 of a unit is written as 1 of the next, and must be exactly that much. Otherwise the
/// label says "1.0 GB" over a top of 1,000 MiB, 2.4 percent short of a gigabyte, and every line is drawn that much
/// too high.
struct ChartScaleTests {
    private static let mebibyte = 1_048_576.0
    private static let gibibyte = 1_073_741_824.0
    private let formatter = VitalsFixture.formatter

    /// A value to round up, in MiB, and the top it rounds to.
    struct Rounding: Sendable, CustomTestStringConvertible {
        let mebibytes: Double
        let top: Double
        var testDescription: String {
            "\(mebibytes) MiB"
        }
    }

    /// 900 MiB used to round to 1,000 MiB; 1,000 and 1,023 MiB already rounded to 1 GiB, counted in gigabytes.
    @Test(arguments: [
        Rounding(mebibytes: 900, top: gibibyte),
        Rounding(mebibytes: 1000, top: gibibyte),
        Rounding(mebibytes: 1023, top: gibibyte),
        Rounding(mebibytes: 801, top: gibibyte),
        Rounding(mebibytes: 800, top: 800 * mebibyte),
        Rounding(mebibytes: 1025, top: 1.2 * gibibyte),
    ])
    func `a top of a thousand binary units is one of the next`(rounding: Rounding) {
        let top = SparklineScale.roundedUp(rounding.mebibytes * Self.mebibyte, base: 1024)
        #expect(abs(top - rounding.top) <= rounding.top * 1e-12, "rounded up to \(top / Self.mebibyte) MiB")
    }

    /// The label beside the chart is what the formatter writes for the top, and the top is exactly that amount.
    @Test(arguments: [900.0, 1000, 1023])
    func `the label at the top of a memory chart names the top exactly`(mebibytes: Double) throws {
        let top = SparklineScale.roundedUp(mebibytes * Self.mebibyte, base: 1024)
        let label = try #require(formatter.memorySizeQuantity(Int64(top.rounded())))
        #expect(label.text == "1.0 GB")
        #expect(top == Self.gibibyte)
    }

    /// Peaks with the tenth of headroom a chart keeps: a peak of 720 to 900 MiB used to get a top of 1,000 MiB.
    @Test(arguments: [
        (850.0, gibibyte), (900, gibibyte), (1000, 1.2 * gibibyte), (1023, 1.2 * gibibyte),
    ] as [(Double, Double)])
    func `a memory chart's top over a peak near a gigabyte`(peak: Double, top expected: Double) {
        let top = SparklineScale.chartTop(peak: peak * Self.mebibyte, unit: .memoryBytes)
        #expect(abs(top - expected) <= expected * 1e-12, "\(peak) MiB has a top of \(top / Self.mebibyte) MiB")
    }

    /// Temperatures are drawn on 0 to 100 °C until the peak comes within a tenth of it, and then on the next round
    /// number, so a chart does not change its scale with every few degrees.
    @Test func `a temperature, a fan's speed and a power have a round top over their own floor`() {
        let tops: [VitalUnit: [Double: Double]] = [
            .celsius: [0: 100, 58: 100, 90: 100, 91: 120, 110: 150],
            .revolutions: [0: 1000, 2350: 3000],
            .watts: [0: 1, 6.1: 8, 14.2: 20],
        ]
        for (unit, expected) in tops {
            for (peak, top) in expected {
                let found = SparklineScale.chartTop(peak: peak, unit: unit)
                #expect(abs(found - top) <= top * 1e-12, "\(unit) \(peak) has a top of \(found)")
            }
        }
    }

    /// The label names the unit where nothing else on the chart does.
    @Test func `the top of a chart of a temperature, a fan's speed or a power is written with its unit`() {
        #expect(ChartPicture.axis(top: 100, unit: .celsius, formatter: formatter) == ("212 °F", nil))
        #expect(ChartPicture.axis(top: 3000, unit: .revolutions, formatter: formatter) == ("3,000 rpm", nil))
        #expect(ChartPicture.axis(top: 8, unit: .watts, formatter: formatter) == ("8.0 W", nil))
        #expect(ChartPicture.axis(top: 1, unit: .fraction, formatter: formatter) == ("100%", nil))
        #expect(ChartPicture.axis(top: 2, unit: .load, formatter: formatter) == ("2.00", nil))
    }

    /// Across sizes from a kilobyte to a terabyte, in both bases, the top counted in the largest unit that leaves it at
    /// least 1 is under 1,000 of that unit, so the label is a round number of the unit it names, and leaves a tenth
    /// of the height above the peak.
    @Test func `every top is under a thousand of the unit it is written in`() {
        for (unit, base) in [(VitalUnit.memoryBytes, 1024.0), (.bytes, 1000), (.bytesPerSecond, 1000)] {
            var peak = 1000.0
            while peak < 2e12 {
                let top = SparklineScale.chartTop(peak: peak, unit: unit)
                var scaled = top
                while scaled >= base {
                    scaled /= base
                }
                #expect(scaled < 1000, "\(unit) peak \(peak) gives a top of \(top)")
                #expect(top >= peak / (1 - SparklineScale.chartHeadroom) * (1 - 1e-12))
                peak *= 1.013
            }
        }
    }
}
