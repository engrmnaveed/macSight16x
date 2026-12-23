// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// What a vital shows and says in each state, and what VoiceOver reads for a tile: label, value, trend.
struct VitalReadoutTests {
    typealias Fix = VitalsFixture

    private func readout(_ metric: VitalMetric) -> VitalReadout {
        let scale = SparklineScale.shared(by: [metric], in: Fix.window)
        return VitalReadout(metric: metric, window: Fix.window, scale: scale, formatter: Fix.formatter)
    }

    // MARK: Values (copy guide §8)

    @Test(arguments: [(0.23, "23%"), (0.61, "61%"), (0.78, "78%")] as [(Double, String)])
    func `a share is written whole and read as written`(value: Double, expected: String) {
        let result = readout(Fix.metric(.fraction, Fix.flat(value)))
        #expect(result.shown == .text(expected))
        #expect(result.spoken == expected)
        #expect(result.trend == .steady)
        #expect(result.spokenWithTrend == "\(expected), steady")
    }

    @Test func `a rate keeps its number and unit apart and reads the unit in words`() throws {
        let result = readout(Fix.metric(.bytesPerSecond, Fix.ramp(from: 1_000_000, to: 4_200_000)))
        let quantity = try #require(Fix.formatter.byteRateQuantity(bytesPerSecond: 4_200_000))
        #expect(result.shown == .quantity(quantity))
        #expect(result.spoken == "4.2 megabytes per second")
        #expect(result.spokenWithTrend == "4.2 megabytes per second, rising")
    }

    @Test func `a storage size keeps its number and unit apart`() throws {
        let result = readout(Fix.metric(.bytes, Fix.flat(412_000_000_000)))
        let quantity = try #require(Fix.formatter.byteSizeQuantity(412_000_000_000))
        #expect(result.shown == .quantity(quantity))
        #expect(result.spoken == "412 gigabytes")
    }

    // MARK: States without a value

    @Test func `not read yet is a block at the value's size, never a zero`() {
        let result = readout(VitalMetric(unit: .fraction, availability: .notAnsweredYet, series: .empty))
        #expect(result.shown == .placeholderBlock)
        #expect(result.spoken == "not read yet")
        #expect(result.trend == nil)
        #expect(result.spokenWithTrend == "not read yet")
    }

    /// An unavailable vital says only the cause the source gave (lead's ruling on M1-11).
    struct UnavailableCase: Sendable, CustomTestStringConvertible {
        let reason: VitalUnavailableReason?
        let spoken: String
        let help: String?

        var testDescription: String {
            spoken
        }
    }

    @Test(arguments: [
        UnavailableCase(reason: nil, spoken: "not available", help: nil),
        UnavailableCase(reason: .notOnThisMac, spoken: "not available on this Mac", help: "Not available on this Mac."),
        UnavailableCase(
            reason: .needsMoreAccess,
            spoken: "not available without more access",
            help: "Not available without more access."
        ),
        UnavailableCase(
            reason: .notSupportedBySystem,
            spoken: "not available on this version of macOS",
            help: "Not available on this version of macOS."
        ),
    ])
    func `unavailable is one word on screen, and its cause only where the source gave one`(case: UnavailableCase) {
        let result = readout(VitalMetric(unit: .fraction, availability: .unavailable(`case`.reason), series: .empty))
        #expect(result.shown == .word("Unavailable"))
        #expect(result.spoken == `case`.spoken)
        #expect(result.help == `case`.help)
        #expect(result.trend == nil)
    }

    @Test func `inside a gap there is no reading, and no trend`() {
        let series = VitalSeries(
            readInterval: nil,
            points: (0 ... 40).map { Fix.point(TimeInterval($0), 0.23) },
            gaps: [Fix.gap(45, 60)]
        )
        let result = readout(Fix.metric(.fraction, series))
        #expect(result.shown == .word("No reading"))
        #expect(result.spoken == "no reading right now")
        #expect(result.trend == nil)
    }

    @Test(arguments: [
        (VitalUnit.fraction, -0.1), (.fraction, .nan), (.fraction, 1.5), (.fraction, 10), (.fraction, 1.000001),
        (.bytesPerSecond, -1), (.bytesPerSecond, .infinity), (.bytes, -5), (.bytes, 1e30),
        (.celsius, -9200), (.celsius, 151), (.revolutions, -1), (.revolutions, 65535), (.watts, 1000), (.watts, .nan),
    ] as [(VitalUnit, Double)])
    func `a value that cannot be right shows the dash and is read as no valid reading`(unit: VitalUnit, value: Double) {
        let result = readout(Fix.metric(unit, VitalSeries(readInterval: nil, points: [Fix.point(59, value)])))
        #expect(result.shown == .invalid)
        #expect(result.spoken == "no valid reading")
        #expect(result.trend == nil)
    }

    /// A reading and its words: the fixture's US English uses Fahrenheit.
    struct Worded: Sendable, CustomTestStringConvertible {
        let unit: VitalUnit
        let value: Double
        let shown: String
        let spoken: String

        var testDescription: String {
            "\(value) \(unit.rawValue)"
        }
    }

    @Test(arguments: [
        Worded(unit: .celsius, value: 58, shown: "136 °F", spoken: "136 degrees Fahrenheit"),
        Worded(unit: .celsius, value: -20, shown: "-4 °F", spoken: "minus 4 degrees Fahrenheit"),
        Worded(unit: .revolutions, value: 2350, shown: "2,350 rpm", spoken: "2,350 revolutions per minute"),
        Worded(unit: .revolutions, value: 0, shown: "Off", spoken: "off"),
        Worded(unit: .revolutions, value: -0.0, shown: "Off", spoken: "off"),
        Worded(unit: .watts, value: 6.1, shown: "6.1 W", spoken: "6.1 watts"),
        Worded(unit: .watts, value: 0, shown: "0 W", spoken: "0 watts"),
    ])
    func `a temperature, a fan's speed and a power are written whole, in the formatter's words`(reading: Worded) {
        let point = Fix.point(59, reading.value)
        let result = readout(Fix.metric(reading.unit, VitalSeries(readInterval: nil, points: [point])))
        #expect(result.shown == .text(reading.shown))
        #expect(result.spoken == reading.spoken)
    }

    /// A share above 1 by no more than what arithmetic adds is 100 percent, not a value that cannot be right.
    @Test(arguments: [1, 1 + 1e-12, 1 + VitalUnit.fractionRoundingError] as [Double])
    func `a share within rounding error of 100 percent reads 100%`(value: Double) {
        let result = readout(Fix.metric(.fraction, VitalSeries(readInterval: nil, points: [Fix.point(59, value)])))
        #expect(result.shown == .text("100%"))
        #expect(result.spoken == "100%")
    }

    /// Every share a tile can show is between 0% and 100%, or "<1%" for a share above zero that rounds to none, so
    /// the widest-text test covers it with "100%".
    @Test func `no share a tile shows is wider than 100%`() {
        let shares = (0 ... 1100).map { Double($0) / 1000 } + [0.9951, 0.99999, 1 + 1e-10, 1.0049, 99.4]
        let written = Set(shares.map { readout(Fix.metric(
            .fraction,
            VitalSeries(readInterval: nil, points: [Fix.point(59, $0)])
        )) }
        .compactMap { readout -> String? in
            if case let .text(text) = readout.shown {
                return text
            }
            #expect(readout.shown == .invalid)
            return nil
        })
        #expect(written == Set((0 ... 100).map { "\($0)%" } + ["<1%"]))
    }

    /// 2a: a source that stopped ten minutes ago with no gap recorded does not show its last value as current.
    @Test func `a stale value reads no reading, beside an empty line`() {
        let stopped = Fix.metric(.fraction, VitalSeries(readInterval: 1, points: [Fix.point(-540, 0.4)]))
        let result = readout(stopped)
        #expect(result.shown == .word("No reading"))
        #expect(result.spoken == "no reading right now")
        #expect(result.trend == nil)
        #expect(stopped.lines(in: Fix.window).isEmpty)
    }

    /// 2b: read hourly, a reading fifty minutes old is the value now, but nothing in the minute says how it moved.
    @Test func `a value with no reading in the window is said without a trend`() {
        let hourly = Fix.metric(.fraction, VitalSeries(readInterval: 3600, points: [Fix.point(-2940, 0.41)]))
        let result = readout(hourly)
        #expect(result.shown == .text("41%"))
        #expect(result.trend == nil)
        #expect(result.spokenWithTrend == "41%")
    }

    @Test func `too few readings for a trend is said`() {
        let result = readout(Fix.metric(.fraction, VitalSeries(readInterval: nil, points: [Fix.point(59, 0.23)])))
        #expect(result.spokenWithTrend == "23%, no trend yet")
    }

    // MARK: Tiles

    private func accessibility(_ tile: GlanceVitalsTile) -> (label: String, value: String) {
        tile.accessibility(in: Fix.window, formatter: Fix.formatter)
    }

    @Test func `a tile reads as label, then value and trend`() {
        let cpu = GlanceVitalsTile(kind: .cpu, content: .single(Fix.metric(.fraction, Fix.ramp(from: 0.4, to: 0.23))))
        let result = accessibility(cpu)
        #expect(result.label == "CPU")
        #expect(result.value == "23%, falling")
    }

    @Test func `the network tile reads received, then sent, each with its trend`() {
        let tile = GlanceVitalsTile(kind: .network, content: .receivedAndSent(
            received: Fix.metric(.bytesPerSecond, Fix.ramp(from: 1_000_000, to: 4_200_000)),
            sent: Fix.metric(.bytesPerSecond, Fix.flat(310_000))
        ))
        let result = accessibility(tile)
        #expect(result.label == "Network")
        #expect(result.value == """
        Received, 4.2 megabytes per second, rising. Sent, 310 kilobytes per second, steady.
        """)
    }

    @Test func `the network tile says a shared state once`() {
        let waiting = VitalMetric(unit: .bytesPerSecond, availability: .notAnsweredYet, series: .empty)
        let tile = GlanceVitalsTile(kind: .network, content: .receivedAndSent(received: waiting, sent: waiting))
        #expect(accessibility(tile).value == "not read yet")
    }

    @Test func `the network tile names each rate when only one is missing`() {
        let tile = GlanceVitalsTile(kind: .network, content: .receivedAndSent(
            received: Fix.metric(.bytesPerSecond, Fix.flat(4_200_000)),
            sent: Fix.metric(
                .bytesPerSecond,
                VitalSeries(readInterval: nil, points: [Fix.point(58, 310_000), Fix.unknown(59)])
            )
        ))
        #expect(accessibility(tile).value == """
        Received, 4.2 megabytes per second, steady. Sent, no reading right now.
        """)
    }

    @Test func `received and sent share one scale, the larger peak's`() {
        let tile = GlanceVitalsTile(kind: .network, content: .receivedAndSent(
            received: Fix.metric(.bytesPerSecond, Fix.flat(4_200_000)),
            sent: Fix.metric(.bytesPerSecond, Fix.flat(310_000))
        ))
        #expect(tile.scale(in: Fix.window).top == 4_200_000)
    }

    @Test(arguments: [
        (GlanceVitalsTile.Kind.cpu, "CPU"), (.memory, "Memory"), (.network, "Network"), (.battery, "Battery"),
        (.disk, "Disk free"),
    ] as [(GlanceVitalsTile.Kind, String)])
    func `each tile has the label of the frame`(kind: GlanceVitalsTile.Kind, label: String) {
        #expect(kind.label == label)
    }
}

/// Tiles write rates in the compact form; VoiceOver reads the exact rate (copy guide §7).
struct TileRateTests {
    typealias Fix = VitalsFixture

    private func network(_ received: Double, _ sent: Double) -> GlanceVitalsTile {
        GlanceVitalsTile(kind: .network, content: .receivedAndSent(
            received: Fix.metric(.bytesPerSecond, Fix.flat(received)),
            sent: Fix.metric(.bytesPerSecond, Fix.flat(sent))
        ))
    }

    @Test func `under 1 KB/s a tile shows <1 KB/s and zero shows 0 KB/s, while VoiceOver reads the bytes`() {
        let tile = network(512, 0)
        let readouts = tile.readouts(in: Fix.window, formatter: Fix.formatter)
        guard case let .quantity(received) = readouts.first?.shown, case let .quantity(sent) = readouts.last?.shown
        else {
            Issue.record("both rates should be quantities")
            return
        }
        #expect(received.text == "<1 KB/s")
        #expect(sent.text == "0 KB/s")
        #expect(tile.accessibility(in: Fix.window, formatter: Fix.formatter).value == """
        Received, 512 bytes per second, steady. Sent, 0 bytes per second, steady.
        """)
    }

    @Test func `the disk tile shows free space, and its trend is its line's`() {
        let falling = VitalSeries(
            readInterval: nil,
            points: (0 ... 60).map { Fix.point(TimeInterval($0), 0.6 - 0.3 * Double($0) / 60) }
        )
        let tile = GlanceVitalsTile(kind: .disk, content: .valueWithLine(
            value: Fix.metric(.bytes, Fix.flat(412_000_000_000)),
            line: Fix.metric(.fraction, falling)
        ))
        let accessibility = tile.accessibility(in: Fix.window, formatter: Fix.formatter)
        #expect(accessibility.label == "Disk free")
        #expect(accessibility.value == "412 gigabytes, falling")
        #expect(tile.scale(in: Fix.window) == .fraction)
    }

    @Test func `a tile's help tag gives the cause only when there is one`() {
        let unavailable = { (reason: VitalUnavailableReason?) in
            GlanceVitalsTile(kind: .battery, content: .single(
                VitalMetric(unit: .fraction, availability: .unavailable(reason), series: .empty)
            ))
        }
        #expect(unavailable(.notOnThisMac)
            .help(in: Fix.window, formatter: Fix.formatter) == "Not available on this Mac.")
        #expect(unavailable(nil).help(in: Fix.window, formatter: Fix.formatter) == nil)
    }
}
