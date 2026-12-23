// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore
@testable import SightVitals
import Testing

/// The network source with readers the test controls: when it is unavailable, and how it asks System Configuration.
@Suite(.timeLimit(.minutes(10)))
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

    static let unknownTotals: [Observed<Double>?] = Array(repeating: .unknown(.notReported), count: 4)

    static func totals(_ readings: MetricReadings) -> [Observed<Double>?] {
        [NetworkMetrics.received, NetworkMetrics.sent, NetworkMetrics.receivedRate, NetworkMetrics.sentRate]
            .map { readings[Fixture.id($0)] }
    }

    /// A source whose first answer has arrived: en0 is Wi-Fi and en7 wired, so the totals count both. The read after
    /// the answer still has no totals, since the read before it counted nothing known; the next read has them all.
    static func answered(_ stand: StandInNetworkReaders) async throws -> NetworkSource {
        let source = NetworkSource(readers: stand.readers)
        _ = try await Self.sample(source, Self.first)
        stand.answer(Self.wifiAndWired)
        await source.waitForKinds()
        #expect(try await Self.totals(Self.sample(source, Self.after(1))) == Self.unknownTotals)
        #expect(try await Self.totals(Self.sample(source, Self.after(1))) == [
            .known(1500),
            .known(500),
            .known(0),
            .known(0),
        ])
        return source
    }

    @Test func `a read does not wait for System Configuration, and the totals wait for its answer`() async throws {
        let stand = StandInNetworkReaders(Self.interfaces)
        let source = NetworkSource(readers: stand.readers)

        // System Configuration has not answered: the read returns at once with every reading but the totals.
        let held = try await Self.sample(source, Self.first)
        #expect(held[Fixture.id(NetworkMetrics.interfaceReceived, "en0")] == .known(1000))
        #expect(held[Fixture.id(NetworkMetrics.connectivity)] == .known(2))
        #expect(Self.totals(held) == Self.unknownTotals)
        #expect(await source.isAskingForKinds)

        stand.answer(Self.wifiAndWired)
        await source.waitForKinds()
        #expect(try await Self.totals(Self.sample(source, Self.after(1))) == Self.unknownTotals)
        let answered = try await Self.sample(source, Self.after(1))
        #expect(Self.totals(answered) == [.known(1500), .known(500), .known(0), .known(0)])
        #expect(stand.asked == 1)
    }

    @Test func `an answer that names no port is not kept, and the next read asks again`() async throws {
        let stand = StandInNetworkReaders(Self.interfaces)
        let source = NetworkSource(readers: stand.readers)

        _ = try await Self.sample(source, Self.first)
        stand.answer(NetworkKindReader.kinds(of: []))
        await source.waitForKinds()

        let unanswered = try await Self.sample(source, Self.after(1))
        #expect(Self.totals(unanswered) == Self.unknownTotals)
        #expect(await source.isAskingForKinds)

        stand.answer(Self.wifiOnly)
        await source.waitForKinds()
        _ = try await Self.sample(source, Self.after(1))
        let answered = try await Self.sample(source, Self.after(1))
        #expect(answered[Fixture.id(NetworkMetrics.received)] == .known(1000))
        #expect(stand.asked == 2)
    }

    @Test func `a port the first answer missed is counted after a minute of sampling`() async throws {
        let stand = StandInNetworkReaders(Self.interfaces)
        let source = NetworkSource(readers: stand.readers)
        _ = try await Self.sample(source, Self.first)
        // The first answer misses en7, as when a port is in the MIB before System Configuration lists it.
        stand.answer(Self.wifiOnly)
        await source.waitForKinds()
        _ = try await Self.sample(source, Self.after(1))

        // One second so far; eleven reads five seconds apart make 56.
        for _ in 0 ..< 11 {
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
        // en7 joins the counted set: the totals are unknown for that read, then go on from 1,500.
        #expect(try await Self.totals(Self.sample(source, Self.after(5))) == Self.unknownTotals)
        let counted = try await Self.sample(source, Self.after(5))
        #expect(counted[Fixture.id(NetworkMetrics.received)] == .known(1500))
        #expect(stand.asked == 2)
    }

    @Test func `an interface that may be a port holds the totals until System Configuration answers`() async throws {
        let stand = StandInNetworkReaders(Array(Self.interfaces.prefix(2)))
        let source = NetworkSource(readers: stand.readers)
        _ = try await Self.sample(source, Self.first)
        stand.answer(Self.wifiOnly)
        await source.waitForKinds()
        _ = try await Self.sample(source, Self.after(1))
        #expect(try await Self.sample(source, Self.after(1))[Fixture.id(NetworkMetrics.received)] == .known(1000))

        stand.set(Self.interfaces)
        let appeared = try await Self.sample(source, Self.after(1))
        #expect(Self.totals(appeared) == Self.unknownTotals)
        #expect(appeared[Fixture.id(NetworkMetrics.interfaceReceived, "en7")] == .known(500))
        #expect(await source.isAskingForKinds)

        stand.answer(Self.wifiAndWired)
        await source.waitForKinds()
        #expect(try await Self.totals(Self.sample(source, Self.after(1))) == Self.unknownTotals)
        #expect(try await Self.sample(source, Self.after(1))[Fixture.id(NetworkMetrics.received)] == .known(1500))
        #expect(stand.asked == 2)
    }

    @Test func `facts have an unknown kind only for an interface that may be a port and has no answer`() async throws {
        let stand = StandInNetworkReaders(Self.interfaces)
        let source = NetworkSource(readers: stand.readers)

        let before = try await source.interfaces()
        #expect(before.map(\.kind) == [.known(.other), .unknown(.notReported), .unknown(.notReported)])

        stand.answer(Self.wifiAndWired)
        await source.waitForKinds()
        let after = try await source.interfaces()
        #expect(after.map(\.kind) == [.known(.other), .known(.wifi), .known(.wired)])
    }

    @Test func `the first read of a sampler run asks again, and keeps the last answer meanwhile`() async throws {
        let stand = StandInNetworkReaders(Self.interfaces)
        let source = try await Self.answered(stand)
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
