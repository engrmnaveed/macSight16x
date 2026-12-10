// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import Testing

struct SightFormatterByteSizeTests {
    /// Every size in the copy guide, in decimal units: one decimal under 10, none from 10 up.
    @Test(arguments: [
        (2_100_000, "2.1 MB"), // "Claude Code sent 2.1 MB to GitHub."
        (61_000_000, "61 MB"),
        (1_200_000, "1.2 MB"),
        (3_400_000, "3.4 MB"),
        (4_100_000, "4.1 MB"),
        (1_100_000, "1.1 MB"),
        (18_000_000, "18 MB"),
        (210_000, "210 KB"),
        (2_300_000, "2.3 MB"),
        (640_000, "640 KB"),
        (4_800_000, "4.8 MB"),
        (5_200_000, "5.2 MB"),
        (240_000_000, "240 MB"),
        (1_400_000, "1.4 MB"),
        (33_000_000, "33 MB"),
        (100_000_000, "100 MB"), // recording limit, E6
        (412_000_000_000, "412 GB"), // disk, §8
        (994_000_000_000, "994 GB"),
    ] as [(Int64, String)])
    func `copy guide examples`(bytes: Int64, expected: String) {
        #expect(Fixture.usEnglish.byteSize(bytes) == expected)
    }

    /// The ticket's boundaries.
    @Test(arguments: [
        (999_000, "999 KB"),
        (1_000_000, "1.0 MB"),
        (9_900_000, "9.9 MB"),
        (10_000_000, "10 MB"),
    ] as [(Int64, String)])
    func `ticket boundaries`(bytes: Int64, expected: String) {
        #expect(Fixture.usEnglish.byteSize(bytes) == expected)
    }

    /// Halves round up. A value that rounds to 10 drops its decimal; one that rounds to 1,000
    /// moves to the next unit, so "10.0 MB" and "1000 KB" never appear.
    @Test(arguments: [
        (0, "0 bytes"),
        (1, "1 byte"),
        (2, "2 bytes"),
        (999, "999 bytes"),
        (1000, "1.0 KB"),
        (1049, "1.0 KB"),
        (1050, "1.1 KB"),
        (9949, "9.9 KB"),
        (9950, "10 KB"),
        (10499, "10 KB"),
        (10500, "11 KB"),
        (999_499, "999 KB"),
        (999_500, "1.0 MB"),
        (9_949_999, "9.9 MB"),
        (9_950_000, "10 MB"),
        (999_499_999, "999 MB"),
        (999_500_000, "1.0 GB"),
        (9_950_000_000, "10 GB"),
        (999_500_000_000, "1.0 TB"),
        (999_500_000_000_000, "1.0 PB"),
        (999_500_000_000_000_000, "1.0 EB"),
    ] as [(Int64, String)])
    func `rounding at each unit switch`(bytes: Int64, expected: String) {
        #expect(Fixture.usEnglish.byteSize(bytes) == expected)
    }

    @Test(arguments: [
        (1_000_000_000_000, "1.0 TB"),
        (1_000_000_000_000_000, "1.0 PB"),
        (1_000_000_000_000_000_000, "1.0 EB"),
        (Int64.max, "9.2 EB"),
    ] as [(Int64, String)])
    func `very large sizes`(bytes: Int64, expected: String) {
        #expect(Fixture.usEnglish.byteSize(bytes) == expected)
    }

    @Test(arguments: [-1, -1_000_000, Int64.min] as [Int64])
    func `negative sizes show the placeholder`(bytes: Int64) {
        #expect(Fixture.usEnglish.byteSize(bytes) == SightFormatter.placeholder)
    }

    @Test func `decimal separator follows the locale`() {
        #expect(Fixture.formatter("de_DE").byteSize(2_100_000) == "2,1 MB")
        #expect(Fixture.formatter("fr_FR").byteSize(61_000_000) == "61 MB")
    }

    /// Every rate in the copy guide, plus boundaries and invalid input.
    @Test(arguments: [
        (4_200_000, "4.2 MB/s"), // "Network ↓ 4.2 MB/s"
        (310_000, "310 KB/s"), // "↑ 310 KB/s"
        (0, "0 bytes/s"),
        (-0.0, "0 bytes/s"),
        (0.4, "0 bytes/s"),
        (0.5, "1 byte/s"),
        (999.4, "999 bytes/s"),
        (999.5, "1.0 KB/s"),
        (999_000, "999 KB/s"),
        (1_000_000, "1.0 MB/s"),
        (9_900_000, "9.9 MB/s"),
        (9_950_000, "10 MB/s"),
        (10_000_000, "10 MB/s"),
        (9e18, "9.0 EB/s"),
    ] as [(Double, String)])
    func `rates`(bytesPerSecond: Double, expected: String) {
        #expect(Fixture.usEnglish.byteRate(bytesPerSecond: bytesPerSecond) == expected)
    }

    @Test(arguments: [-1, -0.6, .nan, .infinity, -.infinity, 1e19, .greatestFiniteMagnitude] as [Double])
    func `invalid rates show the placeholder`(bytesPerSecond: Double) {
        #expect(Fixture.usEnglish.byteRate(bytesPerSecond: bytesPerSecond) == SightFormatter.placeholder)
    }

    // MARK: Memory

    private static let gigabyte: Int64 = 1_073_741_824

    /// Memory sizes of real Macs in binary units, as any amount of memory reads: one decimal under
    /// 10, as for every size. The Mac's installed memory reads whole (`installedMemory(_:)`).
    @Test(arguments: [
        (8, "8.0 GB"),
        (16, "16 GB"),
        (24, "24 GB"), // "Memory 61% of 24 GB", §8
        (36, "36 GB"),
        (64, "64 GB"),
        (128, "128 GB"),
        (512, "512 GB"),
    ] as [(Int64, String)])
    func `memory sizes of real Macs`(gigabytes: Int64, expected: String) {
        #expect(Fixture.usEnglish.memorySize(gigabytes * Self.gigabyte) == expected)
    }

    /// The Mac's installed memory is a whole number of gigabytes, as macOS shows it: an 8 GB Mac
    /// reads "8 GB", not "8.0 GB" (decision #32, copy guide §7). Halves round up.
    @Test(arguments: [
        (8 * gigabyte, "8 GB"),
        (16 * gigabyte, "16 GB"),
        (24 * gigabyte, "24 GB"),
        (192 * gigabyte, "192 GB"),
        (1536 * gigabyte, "1,536 GB"),
        (gigabyte, "1 GB"),
        (gigabyte / 2, "1 GB"), // half a gigabyte rounds up
        (gigabyte * 13 / 2, "7 GB"), // 6.5 GB
        (gigabyte * 6 + gigabyte / 4, "6 GB"),
    ] as [(Int64, String)])
    func `installed memory reads whole gigabytes`(bytes: Int64, expected: String) {
        #expect(Fixture.usEnglish.installedMemory(bytes) == expected)
    }

    /// Under half a gigabyte, no whole number of gigabytes says it: it reads as any memory size.
    @Test func `installed memory under half a gigabyte reads as a memory size`() {
        let formatter = Fixture.usEnglish
        #expect(formatter.installedMemory(536_870_911) == formatter.memorySize(536_870_911))
        #expect(formatter.installedMemory(0) == "0 bytes")
    }

    @Test(arguments: [-1, -Self.gigabyte, Int64.min] as [Int64])
    func `negative installed memory shows the placeholder`(bytes: Int64) {
        #expect(Fixture.usEnglish.installedMemory(bytes) == SightFormatter.placeholder)
        #expect(Fixture.usEnglish.installedMemoryQuantity(bytes) == nil)
    }

    @Test func `installed memory splits into number and unit, and reads in words`() throws {
        let formatter = Fixture.usEnglish
        let quantity = try #require(formatter.installedMemoryQuantity(24 * Self.gigabyte))
        #expect(quantity.number == "24")
        #expect(quantity.unit == "GB")
        #expect(quantity.spokenText == "24 gigabytes")
        #expect(quantity.text == formatter.installedMemory(24 * Self.gigabyte))
        #expect(Fixture.formatter("de_DE").installedMemory(1536 * Self.gigabyte) == "1.536 GB")
        #expect(formatter.installedMemory(Int64.max) == "8,589,934,592 GB")
    }

    /// The same 24 GB of memory reads 26 GB in the decimal units used for storage and network.
    @Test func `memory and storage units differ`() {
        #expect(Fixture.usEnglish.memorySize(25_769_803_776) == "24 GB")
        #expect(Fixture.usEnglish.byteSize(25_769_803_776) == "26 GB")
    }

    /// Memory in use: binary units, with the same rounding and unit switches as decimal sizes.
    @Test(arguments: [
        (15_719_580_303, "15 GB"), // 61% of 24 GB
        (5_690_831_667, "5.3 GB"),
        (10_683_731_148, "9.9 GB"), // just under 9.95 GB
        (10_683_731_149, "10 GB"), // 9.95 GB rounds to 10 and drops its decimal
        (1_073_741_824, "1.0 GB"),
        (1_047_527_424, "999 MB"),
        (1_048_051_712, "1.0 GB"), // 999.5 MB rounds to 1,000, so it moves to GB
        (536_870_912, "512 MB"),
        (1_048_576, "1.0 MB"),
        (1024, "1.0 KB"),
        (1000, "1.0 KB"),
        (999, "999 bytes"),
        (1, "1 byte"),
        (0, "0 bytes"),
    ] as [(Int64, String)])
    func `memory in use`(bytes: Int64, expected: String) {
        #expect(Fixture.usEnglish.memorySize(bytes) == expected)
    }

    @Test(arguments: [
        (1_099_511_627_776, "1.0 TB"),
        (1_125_899_906_842_624, "1.0 PB"),
        (1_152_921_504_606_846_976, "1.0 EB"),
        (Int64.max, "8.0 EB"),
    ] as [(Int64, String)])
    func `very large memory sizes`(bytes: Int64, expected: String) {
        #expect(Fixture.usEnglish.memorySize(bytes) == expected)
    }

    @Test(arguments: [-1, -1_073_741_824, Int64.min] as [Int64])
    func `negative memory sizes show the placeholder`(bytes: Int64) {
        #expect(Fixture.usEnglish.memorySize(bytes) == SightFormatter.placeholder)
    }

    @Test func `memory decimal separator follows the locale`() {
        #expect(Fixture.formatter("de_DE").memorySize(5_690_831_667) == "5,3 GB")
    }
}
