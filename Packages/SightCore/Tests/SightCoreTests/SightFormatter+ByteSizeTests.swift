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
        (24_000_000_000, "24 GB"), // memory, §8 (see the binary-memory test below)
        (412_000_000_000, "412 GB"),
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

    /// 24 GiB of memory is 25.8 billion bytes, which decimal units show as 26 GB.
    /// macOS shows memory in binary units ("24 GB"); the copy guide's rule says decimal.
    @Test func `memory in binary units does not read 24 GB`() {
        #expect(Fixture.usEnglish.byteSize(24 * 1_073_741_824) == "26 GB")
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
}
