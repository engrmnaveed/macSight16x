// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import Testing

/// The number and the unit apart, for views that set them in different styles, and the exact amount in words for
/// VoiceOver. Also the compact form of a rate for vitals tiles (copy guide §7).
struct SightFormatterQuantityTests {
    /// Every rate the rate tests use, valid and not, and the boundaries of every unit.
    private static let rates: [Double] = [
        4_200_000, 310_000, 0, -0.0, 0.4, 0.5, 1, 2, 512, 999.4, 999.5, 1000, 9949, 9950, 999_000, 999_500,
        1_000_000, 9_900_000, 9_950_000, 10_000_000, 999_500_000, 1e12, 1e15, 9e18,
        -1, -0.6, .nan, .infinity, -.infinity, 1e19, .greatestFiniteMagnitude,
    ]

    @Test(arguments: rates)
    func `a rate's parts joined give the rate, and there are none where the rate cannot be right`(
        bytesPerSecond: Double
    ) {
        let formatter = Fixture.usEnglish
        let text = formatter.byteRate(bytesPerSecond: bytesPerSecond)
        let quantity = formatter.byteRateQuantity(bytesPerSecond: bytesPerSecond)
        #expect((quantity?.text ?? SightFormatter.placeholder) == text)
        #expect((quantity == nil) == (text == SightFormatter.placeholder))
    }

    @Test(arguments: [0, 1, 999, 1000, 412_000_000_000, Int64.max, -1, .min] as [Int64])
    func `a size's parts joined give the size`(bytes: Int64) {
        let formatter = Fixture.usEnglish
        #expect((formatter.byteSizeQuantity(bytes)?.text ?? SightFormatter.placeholder) == formatter.byteSize(bytes))
        #expect(
            (formatter.memorySizeQuantity(bytes)?.text ?? SightFormatter.placeholder) == formatter.memorySize(bytes)
        )
    }

    /// A rate, the number and unit it splits into, and how VoiceOver reads it.
    struct SplitRate: Sendable, CustomTestStringConvertible {
        let bytesPerSecond: Double
        let number: String
        let unit: String
        let spoken: String

        var testDescription: String {
            spoken
        }
    }

    @Test(arguments: [
        SplitRate(bytesPerSecond: 4_200_000, number: "4.2", unit: "MB/s", spoken: "4.2 megabytes per second"),
        SplitRate(bytesPerSecond: 310_000, number: "310", unit: "KB/s", spoken: "310 kilobytes per second"),
        SplitRate(bytesPerSecond: 0, number: "0", unit: "bytes/s", spoken: "0 bytes per second"),
        SplitRate(bytesPerSecond: 1, number: "1", unit: "byte/s", spoken: "1 byte per second"),
        SplitRate(bytesPerSecond: 512, number: "512", unit: "bytes/s", spoken: "512 bytes per second"),
        SplitRate(bytesPerSecond: 2_100_000_000, number: "2.1", unit: "GB/s", spoken: "2.1 gigabytes per second"),
        SplitRate(bytesPerSecond: 3e12, number: "3.0", unit: "TB/s", spoken: "3.0 terabytes per second"),
        SplitRate(bytesPerSecond: 3e15, number: "3.0", unit: "PB/s", spoken: "3.0 petabytes per second"),
        SplitRate(bytesPerSecond: 3e18, number: "3.0", unit: "EB/s", spoken: "3.0 exabytes per second"),
    ])
    func `a rate splits into number and unit, and reads in words`(rate: SplitRate) throws {
        // The first two are the copy guide's network rates (§8).
        let quantity = try #require(Fixture.usEnglish.byteRateQuantity(bytesPerSecond: rate.bytesPerSecond))
        #expect(quantity.number == rate.number)
        #expect(quantity.unit == rate.unit)
        #expect(quantity.spokenText == rate.spoken)
    }

    @Test func `a size reads in words without a period`() throws {
        let quantity = try #require(Fixture.usEnglish.byteSizeQuantity(412_000_000_000)) // disk free, §8
        #expect(quantity.number == "412")
        #expect(quantity.unit == "GB")
        #expect(quantity.spokenText == "412 gigabytes")
        #expect(try #require(Fixture.usEnglish.byteSizeQuantity(1)).spokenText == "1 byte")
    }

    @Test func `the number follows the locale and the unit stays US English`() throws {
        let quantity = try #require(Fixture.formatter("de_DE").byteRateQuantity(bytesPerSecond: 4_200_000))
        #expect(quantity.number == "4,2")
        #expect(quantity.unit == "MB/s")
        #expect(quantity.spokenText == "4,2 megabytes per second")
    }

    // MARK: Compact form (vitals tiles)

    @Test(arguments: [
        SplitRate(bytesPerSecond: 0, number: "0", unit: "KB/s", spoken: "0 bytes per second"),
        SplitRate(bytesPerSecond: 0.4, number: "0", unit: "KB/s", spoken: "0 bytes per second"),
        SplitRate(bytesPerSecond: 0.5, number: "<1", unit: "KB/s", spoken: "1 byte per second"),
        SplitRate(bytesPerSecond: 1, number: "<1", unit: "KB/s", spoken: "1 byte per second"),
        SplitRate(bytesPerSecond: 512, number: "<1", unit: "KB/s", spoken: "512 bytes per second"),
        SplitRate(bytesPerSecond: 999, number: "<1", unit: "KB/s", spoken: "999 bytes per second"),
        SplitRate(bytesPerSecond: 999.4, number: "<1", unit: "KB/s", spoken: "999 bytes per second"),
        SplitRate(bytesPerSecond: 999.5, number: "1.0", unit: "KB/s", spoken: "1.0 kilobytes per second"),
        SplitRate(bytesPerSecond: 1000, number: "1.0", unit: "KB/s", spoken: "1.0 kilobytes per second"),
        SplitRate(bytesPerSecond: 4_200_000, number: "4.2", unit: "MB/s", spoken: "4.2 megabytes per second"),
    ])
    func `the compact form reads zero as 0 KB/s, under 1 KB/s as <1 KB/s, and the rest as usual`(
        rate: SplitRate
    ) throws {
        let quantity = try #require(Fixture.usEnglish.compactByteRateQuantity(bytesPerSecond: rate.bytesPerSecond))
        #expect(quantity.number == rate.number)
        #expect(quantity.unit == rate.unit)
        #expect(quantity.spokenText == rate.spoken, "VoiceOver reads the exact rate")
    }

    @Test(arguments: [1000, 9950, 999_000, 4_200_000, 9e18] as [Double])
    func `from 1 KB/s up the compact form is the usual one`(bytesPerSecond: Double) {
        let formatter = Fixture.usEnglish
        #expect(
            formatter.compactByteRateQuantity(bytesPerSecond: bytesPerSecond)
                == formatter.byteRateQuantity(bytesPerSecond: bytesPerSecond)
        )
    }

    @Test(arguments: [-1, -0.6, .nan, .infinity, 1e19] as [Double])
    func `a rate that cannot be right has no compact form either`(bytesPerSecond: Double) {
        #expect(Fixture.usEnglish.compactByteRateQuantity(bytesPerSecond: bytesPerSecond) == nil)
    }
}
