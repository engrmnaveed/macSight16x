// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore
@testable import SightVitals
import Testing

/// The network source with readers the test controls: when it is unavailable, and how it asks System Configuration.
struct NetworkSourceReadersTests {
    typealias Fixture = NetworkFixtures

    static let start = Date(timeIntervalSinceReferenceDate: 0)
    static let first = SampleContext(time: start, sincePrevious: nil, isContinuous: false)

    static func after(_ seconds: Int64) -> SampleContext {
        SampleContext(time: start, sincePrevious: .seconds(seconds), isContinuous: true)
    }

    static let interfaces = [
        Fixture.interface("lo0", linkType: IFT_LOOP, received: 7000, sent: 7000),
        Fixture.interface("en0", received: 1000, sent: 400),
        Fixture.interface("en7", received: 500, sent: 100),
    ]

    static let wifiOnly: StandInNetworkReaders.Kinds = .known([ObservedString("en0"): .wifi])
    static let wifiAndWired: StandInNetworkReaders.Kinds = .known([
        ObservedString("en0"): .wifi,
        ObservedString("en7"): .wired,
    ])

    static func sample(_ source: NetworkSource, _ context: SampleContext) async throws -> MetricReadings {
        let readings = try await source.sample(context: context)
        #expect(NetworkSource.available.contradictions(in: readings).isEmpty)
        return readings
    }

    @Test(arguments: [nil, []] as [[NetworkInterfaceCounters]?])
    func `without the interface MIB the source is unavailable`(interfaces: [NetworkInterfaceCounters]?) async {
        let stand = StandInNetworkReaders(interfaces)
        let source = NetworkSource(readers: stand.readers)

        #expect(await source.capabilities() == .unavailable(.interfaceMissing))
        await #expect(throws: SampleFailure.unavailable(.interfaceMissing)) {
            try await source.sample(context: Self.first)
        }
        await #expect(throws: SampleFailure.unavailable(.interfaceMissing)) {
            try await source.interfaces()
        }
        #expect(stand.asked == 0)
    }

    @Test func `a read does not wait for System Configuration, and the totals wait for its answer`() async throws {
        let stand = StandInNetworkReaders(Self.interfaces)
        let source = NetworkSource(readers: stand.readers)

        // System Configuration has not answered: the read returns at once with every reading but the totals.
        let held = try await Self.sample(source, Self.first)
        #expect(held[Fixture.id(NetworkMetrics.interfaceReceived, "en0")] == .known(1000))
        #expect(held[Fixture.id(NetworkMetrics.connectivity)] == .known(2))
        for name in [
            NetworkMetrics.received,
            NetworkMetrics.sent,
            NetworkMetrics.receivedRate,
            NetworkMetrics.sentRate,
        ] {
            #expect(held[Fixture.id(name)] == .unknown(.notReported))
        }
        #expect(await source.isAskingForKinds)

        stand.answer(Self.wifiAndWired)
        await source.waitForKinds()
        let answered = try await Self.sample(source, Self.after(1))
        #expect(answered[Fixture.id(NetworkMetrics.received)] == .known(1500))
        #expect(answered[Fixture.id(NetworkMetrics.sent)] == .known(500))
        #expect(stand.asked == 1)
    }

    @Test func `an answer that names no port is not kept, and the next read asks again`() async throws {
        let stand = StandInNetworkReaders(Self.interfaces)
        let source = NetworkSource(readers: stand.readers)

        _ = try await Self.sample(source, Self.first)
        stand.answer(NetworkKindReader.kinds(of: []))
        await source.waitForKinds()

        let unanswered = try await Self.sample(source, Self.after(1))
        #expect(unanswered[Fixture.id(NetworkMetrics.received)] == .unknown(.notReported))
        #expect(await source.isAskingForKinds)

        stand.answer(Self.wifiOnly)
        await source.waitForKinds()
        let answered = try await Self.sample(source, Self.after(1))
        #expect(answered[Fixture.id(NetworkMetrics.received)] == .known(1000))
        #expect(stand.asked == 2)
    }

    @Test func `the kinds are asked for again after a minute of sampling`() async throws {
        let stand = StandInNetworkReaders(Self.interfaces)
        let source = NetworkSource(readers: stand.readers)
        _ = try await Self.sample(source, Self.first)
        // The first answer misses en7, as when a port is in the MIB before System Configuration lists it.
        stand.answer(Self.wifiOnly)
        await source.waitForKinds()

        for _ in 1 ..< 12 {
            let readings = try await Self.sample(source, Self.after(5))
            #expect(readings[Fixture.id(NetworkMetrics.received)] == .known(1000))
        }
        #expect(await !source.isAskingForKinds)

        // Sixty seconds of sampling: the read asks again, and keeps the last answer until the new one arrives.
        let asking = try await Self.sample(source, Self.after(5))
        #expect(asking[Fixture.id(NetworkMetrics.received)] == .known(1000))
        #expect(await source.isAskingForKinds)

        stand.answer(Self.wifiAndWired)
        await source.waitForKinds()
        let refreshed = try await Self.sample(source, Self.after(5))
        #expect(refreshed[Fixture.id(NetworkMetrics.received)] == .known(1500))
        #expect(stand.asked == 2)
    }

    @Test func `an interface that appears makes the source ask again`() async throws {
        let stand = StandInNetworkReaders(Array(Self.interfaces.prefix(2)))
        let source = NetworkSource(readers: stand.readers)
        _ = try await Self.sample(source, Self.first)
        stand.answer(Self.wifiOnly)
        await source.waitForKinds()
        #expect(try await Self.sample(source, Self.after(1))[Fixture.id(NetworkMetrics.received)] == .known(1000))

        stand.set(Self.interfaces)
        let appeared = try await Self.sample(source, Self.after(1))
        #expect(appeared[Fixture.id(NetworkMetrics.received)] == .unknown(.notReported))
        #expect(appeared[Fixture.id(NetworkMetrics.interfaceReceived, "en7")] == .known(500))

        stand.answer(Self.wifiAndWired)
        await source.waitForKinds()
        #expect(try await Self.sample(source, Self.after(1))[Fixture.id(NetworkMetrics.received)] == .known(1500))
        #expect(stand.asked == 2)
    }

    @Test func `facts have unknown kinds until System Configuration answers`() async throws {
        let stand = StandInNetworkReaders(Self.interfaces)
        let source = NetworkSource(readers: stand.readers)

        let before = try await source.interfaces()
        #expect(before.map(\.kind) == Array(repeating: .unknown(.notReported), count: 3))

        stand.answer(Self.wifiAndWired)
        await source.waitForKinds()
        let after = try await source.interfaces()
        #expect(after.map(\.kind) == [.known(.other), .known(.wifi), .known(.wired)])
    }

    /// A source whose first answer has arrived and been used by one read: en0 is Wi-Fi and en7 wired, so the totals
    /// count both. The read after the answer has known totals but not yet known total rates, since the read before
    /// it had no answer; the next read has both.
    static func answered(_ stand: StandInNetworkReaders) async throws -> NetworkSource {
        let source = NetworkSource(readers: stand.readers)
        _ = try await Self.sample(source, Self.first)
        stand.answer(Self.wifiAndWired)
        await source.waitForKinds()
        let answered = try await Self.sample(source, Self.after(1))
        #expect(Self.totals(answered) == [.known(1500), .known(500), .unknown(.notReported), .unknown(.notReported)])
        return source
    }

    static func totals(_ readings: MetricReadings) -> [Observed<Double>?] {
        [NetworkMetrics.received, NetworkMetrics.sent, NetworkMetrics.receivedRate, NetworkMetrics.sentRate]
            .map { readings[Fixture.id($0)] }
    }

    @Test func `a VPN tunnel coming and going leaves the totals and their rates known`() async throws {
        let stand = StandInNetworkReaders(Self.interfaces)
        let source = try await Self.answered(stand)
        #expect(try await Self.sample(source, Self.after(1))[Fixture.id(NetworkMetrics.receivedRate)] == .known(0))

        let tunnel = Fixture.interface("utun4", linkType: IFT_OTHER, received: 900, sent: 900)
        stand.set(Self.interfaces + [tunnel])
        let connected = try await Self.sample(source, Self.after(1))
        #expect(Self.totals(connected) == [.known(1500), .known(500), .known(0), .known(0)])
        #expect(connected[Fixture.id(NetworkMetrics.interfaceReceived, "utun4")] == .known(900))

        stand.set(Self.interfaces)
        let disconnected = try await Self.sample(source, Self.after(1))
        #expect(Self.totals(disconnected) == [.known(1500), .known(500), .known(0), .known(0)])
        #expect(await !source.isAskingForKinds)
        #expect(stand.asked == 1)
    }

    @Test func `a port that goes away keeps the answer`() async throws {
        let stand = StandInNetworkReaders(Self.interfaces)
        let source = try await Self.answered(stand)
        _ = try await Self.sample(source, Self.after(1))

        stand.set(Array(Self.interfaces.prefix(2)))
        let gone = try await Self.sample(source, Self.after(1))
        // Its traffic since the last read is lost, so that read's total rates are unknown, as always.
        #expect(Self.totals(gone) == [.known(1000), .known(400), .unknown(.notReported), .unknown(.notReported)])
        let next = try await Self.sample(source, Self.after(1))
        #expect(Self.totals(next) == [.known(1000), .known(400), .known(0), .known(0)])
        #expect(await !source.isAskingForKinds)
        #expect(stand.asked == 1)
    }

    @Test func `a later answer that leaves out a port that is still present does not drop it`() async throws {
        let stand = StandInNetworkReaders(Self.interfaces)
        let source = try await Self.answered(stand)
        for _ in 0 ..< 12 {
            _ = try await Self.sample(source, Self.after(5))
        }
        #expect(await source.isAskingForKinds)

        // System Configuration's answer a minute later is short: it leaves en7 out.
        stand.answer(Self.wifiOnly)
        await source.waitForKinds()
        let readings = try await Self.sample(source, Self.after(5))
        #expect(Self.totals(readings) == [.known(1500), .known(500), .known(0), .known(0)])
        #expect(try await source.interfaces().map(\.kind) == [.known(.other), .known(.wifi), .known(.wired)])
    }

    @Test func `the first read of a sampler run asks again, and keeps the last answer meanwhile`() async throws {
        let stand = StandInNetworkReaders(Self.interfaces)
        let source = try await Self.answered(stand)
        _ = try await Self.sample(source, Self.after(1))
        #expect(await !source.isAskingForKinds)

        let restarted = try await Self.sample(source, Self.first)
        #expect(await source.isAskingForKinds)
        #expect(restarted[Fixture.id(NetworkMetrics.received)] == .known(1500))

        stand.answer(Self.wifiAndWired)
        await source.waitForKinds()
        #expect(stand.asked == 2)
    }

    @Test func `a request that never returns does not keep the source alive`() async throws {
        let stand = StandInNetworkReaders(Self.interfaces)
        weak var released: NetworkSource?
        do {
            let source = NetworkSource(readers: stand.readers)
            released = source
            _ = try await Self.sample(source, Self.first)
            #expect(await source.isAskingForKinds)
        }
        #expect(released == nil)
        // Let the request end, so the test leaves nothing waiting.
        stand.answer(.unknown(.notReported))
    }
}
