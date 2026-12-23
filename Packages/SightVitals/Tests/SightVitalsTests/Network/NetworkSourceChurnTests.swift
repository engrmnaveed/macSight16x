// SPDX-License-Identifier: Apache-2.0

import Darwin
import SightCore
@testable import SightVitals
import Testing

/// The network source as interfaces come and go, and as System Configuration's answers change.
@Suite(.timeLimit(.minutes(10)))
struct NetworkSourceChurnTests {
    typealias Fixture = NetworkFixtures
    typealias Readers = NetworkSourceReadersTests

    static let interfaces = Readers.interfaces
    static let wifiOnly = Readers.wifiOnly
    static let wifiAndWired = Readers.wifiAndWired
    static let unknownTotals = Readers.unknownTotals

    static func after(_ seconds: Int64) -> SampleContext {
        Readers.after(seconds)
    }

    static var first: SampleContext {
        Readers.first
    }

    static func sample(_ source: NetworkSource, _ context: SampleContext) async throws -> MetricReadings {
        try await Readers.sample(source, context)
    }

    static func totals(_ readings: MetricReadings) -> [Observed<Double>?] {
        Readers.totals(readings)
    }

    static func answered(_ stand: StandInNetworkReaders) async throws -> NetworkSource {
        try await Readers.answered(stand)
    }

    @Test func `a VPN tunnel coming and going leaves the totals and their rates known`() async throws {
        let stand = StandInNetworkReaders(Self.interfaces)
        let source = try await Self.answered(stand)

        let tunnel = Fixture.interface("utun4", linkType: IFT_OTHER, received: 900, sent: 900)
        stand.set(Self.interfaces + [tunnel])
        let connected = try await Self.sample(source, Self.after(1))
        #expect(Self.totals(connected) == [.known(1500), .known(500), .known(0), .known(0)])
        #expect(connected[Fixture.id(NetworkMetrics.interfaceReceived, "utun4")] == .known(900))
        // System Configuration is still asked about the new interface, beside the read.
        #expect(await source.isAskingForKinds)
        stand.answer(Self.wifiAndWired)
        await source.waitForKinds()
        #expect(try await Self.totals(Self.sample(source, Self.after(1))) == [
            .known(1500),
            .known(500),
            .known(0),
            .known(0),
        ])

        stand.set(Self.interfaces)
        let disconnected = try await Self.sample(source, Self.after(1))
        #expect(Self.totals(disconnected) == [.known(1500), .known(500), .known(0), .known(0)])
        #expect(await !source.isAskingForKinds)
        #expect(stand.asked == 2)
    }

    @Test func `a port that goes away keeps the answer, and the totals are unknown for that read only`() async throws {
        let stand = StandInNetworkReaders(Self.interfaces)
        let source = try await Self.answered(stand)

        stand.set(Array(Self.interfaces.prefix(2)))
        // The totals would fall by en7's counters, and its traffic since the last read is lost.
        #expect(try await Self.totals(Self.sample(source, Self.after(1))) == Self.unknownTotals)
        let next = try await Self.sample(source, Self.after(1))
        #expect(Self.totals(next) == [.known(1000), .known(400), .known(0), .known(0)])
        #expect(await !source.isAskingForKinds)
        #expect(stand.asked == 1)
    }

    @Test func `a later answer that leaves out a port that is still present does not drop it`() async throws {
        let stand = StandInNetworkReaders(Self.interfaces)
        let source = try await Self.answered(stand)
        _ = try await Self.sample(source, Self.first)
        #expect(await source.isAskingForKinds)

        // System Configuration's next answer is short: it leaves en7 out.
        stand.answer(Self.wifiOnly)
        await source.waitForKinds()
        let readings = try await Self.sample(source, Self.after(1))
        #expect(Self.totals(readings) == [.known(1500), .known(500), .known(0), .known(0)])
        #expect(try await source.interfaces().map(\.kind) == [.known(.other), .known(.wifi), .known(.wired)])
    }

    @Test func `a port left out by three answers in a row is dropped`() async throws {
        let stand = StandInNetworkReaders(Self.interfaces)
        let source = try await Self.answered(stand)
        // A read that starts a sampler run asks again: three short answers in a row.
        for _ in 0 ..< 2 {
            _ = try await Self.sample(source, Self.first)
            stand.answer(Self.wifiOnly)
            await source.waitForKinds()
            #expect(try await Self.sample(source, Self.after(1))[Fixture.id(NetworkMetrics.received)] == .known(1500))
        }
        _ = try await Self.sample(source, Self.first)
        stand.answer(Self.wifiOnly)
        await source.waitForKinds()

        #expect(try await Self.totals(Self.sample(source, Self.after(1))) == Self.unknownTotals)
        #expect(try await Self.sample(source, Self.after(1))[Fixture.id(NetworkMetrics.received)] == .known(1000))
        #expect(stand.asked == 4)
    }

    @Test func `a name that comes back is a new interface`() async throws {
        let stand = StandInNetworkReaders(Self.interfaces)
        let source = try await Self.answered(stand)

        // The port en7 goes away, and something that is not a port takes its name.
        stand.set(Array(Self.interfaces.prefix(2)))
        _ = try await Self.sample(source, Self.after(1))
        stand.set(Array(Self.interfaces.prefix(2)) + [Fixture.interface("en7", received: 50, sent: 50)])
        let returned = try await Self.sample(source, Self.after(1))
        #expect(Self.totals(returned) == Self.unknownTotals)
        #expect(await source.isAskingForKinds)

        stand.answer(Self.wifiOnly)
        await source.waitForKinds()
        _ = try await Self.sample(source, Self.after(1))
        let readings = try await Self.sample(source, Self.after(1))
        #expect(Self.totals(readings) == [.known(1000), .known(400), .known(0), .known(0)])
        #expect(try await source.interfaces().map(\.kind) == [.known(.other), .known(.wifi), .known(.other)])
    }

    @Test func `an interface presumed other is counted once System Configuration says it is a port`() async throws {
        let stand = StandInNetworkReaders(Self.interfaces)
        let source = try await Self.answered(stand)

        // A modem whose link type is IFT_OTHER: other at once, so the totals stay known while System Configuration
        // is asked about it.
        let modem = Fixture.interface("en9", linkType: IFT_OTHER, received: 300, sent: 30)
        stand.set(Self.interfaces + [modem])
        let appeared = try await Self.sample(source, Self.after(1))
        #expect(Self.totals(appeared) == [.known(1500), .known(500), .known(0), .known(0)])
        #expect(await source.isAskingForKinds)

        stand.answer(.known([
            ObservedString("en0"): .wifi,
            ObservedString("en7"): .wired,
            ObservedString("en9"): .wired,
        ]))
        await source.waitForKinds()
        #expect(try await Self.totals(Self.sample(source, Self.after(1))) == Self.unknownTotals)
        let counted = try await Self.sample(source, Self.after(1))
        #expect(Self.totals(counted) == [.known(1800), .known(530), .known(0), .known(0)])
    }

    @Test func `a port that goes and comes back while a request is out is asked about again`() async throws {
        let stand = StandInNetworkReaders(Self.interfaces)
        let source = try await Self.answered(stand)

        // A request goes out as a sampler run starts.
        _ = try await Self.sample(source, Self.first)
        #expect(await source.isAskingForKinds)
        // The wired port en7 goes away, and comes back, before the answer arrives.
        stand.set(Array(Self.interfaces.prefix(2)))
        _ = try await Self.sample(source, Self.after(1))
        stand.set(Self.interfaces)
        #expect(try await Self.totals(Self.sample(source, Self.after(1))) == Self.unknownTotals)

        // The answer was produced while en7 was unplugged, so it leaves it out. It does not answer for the en7 that
        // came back: en7 stays unknown, the totals stay unknown, and the source asks again.
        stand.answer(Self.wifiOnly)
        await source.waitForKinds()
        #expect(try await Self.totals(Self.sample(source, Self.after(1))) == Self.unknownTotals)
        #expect(await source.isAskingForKinds)
        #expect(try await source.interfaces().map(\.kind) == [.known(.other), .known(.wifi), .unknown(.notReported)])

        stand.answer(Self.wifiAndWired)
        await source.waitForKinds()
        #expect(stand.asked == 3)
        #expect(try await Self.totals(Self.sample(source, Self.after(1))) == Self.unknownTotals)
        let counted = try await Self.sample(source, Self.after(1))
        #expect(Self.totals(counted) == [.known(1500), .known(500), .known(0), .known(0)])
    }
}
