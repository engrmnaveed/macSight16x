// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import Testing

/// Timestamps at the resolution the interface states, in powers of ten or of two, without traps at the extremes.
struct PcapngTimestampResolutionTests {
    @Test func `the byte says the base and the exponent`() {
        #expect(PcapngTimestampResolution.microseconds.rawValue == 6)
        #expect(PcapngTimestampResolution.nanoseconds.rawValue == 9)
        #expect(PcapngTimestampResolution.decimal(exponent: 3)?.rawValue == 3)
        #expect(PcapngTimestampResolution.binary(exponent: 10)?.rawValue == 0x8A)
        #expect(PcapngTimestampResolution.decimal(exponent: 128) == nil)
        #expect(PcapngTimestampResolution.binary(exponent: 128) == nil)
        let binary = PcapngTimestampResolution(rawValue: 0x8A)
        #expect(binary.isBinary)
        #expect(binary.exponent == 10)
        #expect(!PcapngTimestampResolution.nanoseconds.isBinary)
    }

    /// A count of units at a resolution, and how long it lasts.
    struct Conversion: Sendable {
        let raw: UInt8
        let units: UInt64
        let duration: Duration

        init(_ raw: UInt8, _ units: UInt64, _ duration: Duration) {
            self.raw = raw
            self.units = units
            self.duration = duration
        }
    }

    static let conversions: [Conversion] = [
        Conversion(6, 1_500_000, .seconds(1) + .milliseconds(500)),
        Conversion(9, 1_500_000_000, .seconds(1) + .milliseconds(500)),
        Conversion(0, 3, .seconds(3)),
        Conversion(3, 1, .milliseconds(1)),
        Conversion(18, 1, Duration(attoseconds: 1)),
        Conversion(19, 20, Duration(attoseconds: 2)),
        Conversion(0x80, 3, .seconds(3)),
        Conversion(0x8A, 1536, .seconds(1) + .milliseconds(500)),
        Conversion(0x81, 1, .milliseconds(500)),
        Conversion(0x80 | 60, 1 << 60, .seconds(1)),
    ]

    @Test(arguments: conversions)
    func `units become a duration and back`(_ conversion: Conversion) {
        let resolution = PcapngTimestampResolution(rawValue: conversion.raw)
        #expect(resolution.duration(of: conversion.units) == conversion.duration)
        #expect(resolution.units(of: conversion.duration) == conversion.units)
    }

    @Test func `every resolution turns every extreme count into a duration and back without a trap`() {
        for raw in 0 ... 255 {
            let resolution = PcapngTimestampResolution(rawValue: UInt8(raw))
            for units: UInt64 in [0, 1, 2, 999, 1 << 32, 1 << 63, UInt64.max - 1, UInt64.max] {
                let duration = resolution.duration(of: units)
                #expect(duration >= .zero)
                // Back to units, rounded down: never more than were there.
                if let back = resolution.units(of: duration) {
                    #expect(back <= units, "resolution \(raw), \(units) units")
                }
            }
            #expect(resolution.units(of: .seconds(-1)) == nil)
            _ = resolution.units(of: Duration(attoseconds: Int128.max))
        }
    }

    @Test func `the coarsest and finest resolutions keep their extremes`() {
        // 10^0 seconds: the largest count is about 5.8 * 10^11 years, which fits.
        let seconds = PcapngTimestampResolution(rawValue: 0)
        #expect(seconds.duration(of: .max) == .seconds(Int64.max) * 2 + .seconds(1))
        // 10^-127 and 2^-127 seconds: any count is less than an attosecond.
        #expect(PcapngTimestampResolution(rawValue: 0x7F).duration(of: .max) == .zero)
        #expect(PcapngTimestampResolution(rawValue: 0xFF).duration(of: .max) == .zero)
        #expect(PcapngTimestampResolution(rawValue: 0x7F).units(of: .zero) == 0)
        #expect(PcapngTimestampResolution(rawValue: 0x7F).units(of: Duration(attoseconds: 1)) == nil)
    }

    @Test func `the context adds the interface's offset and refuses a time before it`() {
        let context = PcapngPacketContext(interface: PcapngInterface(linkType: .raw, timestampOffset: Int64.max))
        let packet = PcapngPacket(interfaceID: 0, timestamp: .max, originalLength: 0, data: [])
        let latest = Duration.seconds(Int64.max) + PcapngTimestampResolution.microseconds.duration(of: .max)
        #expect(context.time(of: packet) == .known(latest))
        #expect(context.timestamp(for: .zero) == nil)
        #expect(context.timestamp(for: Duration(attoseconds: Int128.min)) == nil)

        let plain = PcapngPacketContext(interface: PcapngInterface(linkType: .raw, timestampOffset: Int64.min))
        #expect(plain.timestamp(for: Duration(attoseconds: Int128.max)) == nil)
        let first = PcapngPacket(interfaceID: 0, timestamp: 0, originalLength: 0, data: [])
        #expect(plain.time(of: first) == .known(.seconds(Int64.min)))
    }
}
