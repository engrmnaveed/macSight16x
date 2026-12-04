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
}
