// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// What the network dropdown shows (A7c; docs/engineering/views.md §6.6, §6.7): the rates over the hour, "Offline" only
/// while the network path reads not connected, each interface as the address row needs it, and no list of processes.
extension DropdownFeedTests {
    @Test func `the network dropdown reads A7c's figures from the sampler and the network's facts`() async throws {
        let world = await Self.world(first: -300)
        await world.feed.open()
        await world.feed.show(.network)
        // Half a second on: a source is read a few microseconds after its wakeup.
        world.clock.set(Self.now.addingTimeInterval(0.5))
        await world.feed.refresh()
        let model = try #require(Self.network(world.feed))
        #expect(model.window.duration == 3600)
        #expect(SystemDemoTests.reads(model.received, 4_200_000, at: model.now))
        #expect(SystemDemoTests.reads(model.sent, 310_000, at: model.now))
        #expect(model.received.unit == .bytesPerSecond && model.sent.unit == .bytesPerSecond)
        #expect(model.received.series.points.count == 301 && model.sent.series.points.count == 301)
        #expect(!model.isOffline)
        guard case let .known(ports) = model.ports else {
            Issue.record("The interfaces were read")
            return
        }
        #expect(ports.map(\.isCounted) == [.known(true), .known(false)])
        #expect(ports.first?.ipv4Addresses == [ObservedString("192.0.2.24")])
        #expect(ports.first?.ipv6Addresses == [ObservedString("2001:db8::24")])
    }

    /// The chart's two lines read the hour once, then only what is new; nothing else of the hour is read.
    @Test func `the network chart's lines read the hour once, then only what is new`() async {
        let world = await Self.world()
        await world.feed.open()
        await world.provider.forgetPointReads()
        await world.feed.show(.network)
        let lines = [NetworkMetrics.receivedRate, NetworkMetrics.sentRate].map { MetricID($0) }
        let first = await world.provider.pointReads.filter { lines.contains($0.metric) }
        #expect(first.map(\.since) == Array(repeating: Self.now.addingTimeInterval(-3660), count: 2))
        await world.provider.record(Self.samples(from: 1, to: 2))
        world.clock.set(Self.now.addingTimeInterval(2.5))
        await world.provider.forgetPointReads()
        await world.feed.refresh()
        let next = await world.provider.pointReads
        #expect(next.count == 3 && next.allSatisfy { $0.since > Self.now.addingTimeInterval(-69) })
        #expect(next.allSatisfy { lines.contains($0.metric) || $0.metric.name == NetworkMetrics.connectivity })
    }

    // MARK: - Offline

    /// What the network path reads now, and whether the header says "Offline".
    struct Path: Sendable, CustomTestStringConvertible {
        let testDescription: String
        /// The reading, or `nil` for none that gave a state.
        let reading: Double?
        /// How long before "now" it was read.
        var age: TimeInterval = 0.5
        let isOffline: Bool
    }

    nonisolated static let paths: [Path] = [
        Path(testDescription: "connected", reading: 2, isOffline: false),
        Path(testDescription: "not connected", reading: 0, isOffline: true),
        Path(testDescription: "needs a connection", reading: 1, isOffline: false),
        Path(testDescription: "not reported", reading: nil, isOffline: false),
        Path(testDescription: "not one of the states", reading: 7, isOffline: false),
        Path(testDescription: "not connected, too long ago", reading: 0, age: 60, isOffline: false),
    ]

    @Test(arguments: paths)
    func `the network dropdown says offline only while the path reads not connected`(path: Path) async throws {
        let world = await Self.world(minute: false)
        await world.provider.record(MetricSample(
            source: NetworkMetrics.source,
            time: Self.now.addingTimeInterval(-path.age),
            readings: [MetricID(NetworkMetrics.connectivity): SystemSample.reading(path.reading)]
        ))
        await world.feed.open()
        await world.feed.show(.network)
        let model = try #require(Self.network(world.feed))
        #expect(model.isOffline == path.isOffline)
    }

    // MARK: - The interfaces

    /// Only a port counts. What the system has not said yet stays unknown, so the row waits and never says "None".
    @Test func `each interface keeps its kind, its state and its addresses`() {
        typealias Port = NetworkDropdown.Port
        let kinds: [(Observed<NetworkInterfaceKind>, Observed<Bool>)] = [
            (.known(.wifi), .known(true)),
            (.known(.wired), .known(true)),
            (.known(.cellular), .known(true)),
            (.known(.other), .known(false)),
            (.unknown(.notReported), .unknown(.notReported)),
        ]
        for (kind, isCounted) in kinds {
            for isUp in [true, false] {
                let made = DropdownReadings.port(Self.port("en9", kind, isUp: isUp, ipv4: ["192.0.2.9"]))
                #expect(made == Port(
                    isCounted: isCounted,
                    isUp: isUp,
                    ipv4Addresses: [ObservedString("192.0.2.9")],
                    ipv6Addresses: []
                ))
            }
        }
    }

    @Test(arguments: [UnknownReason.notReported, .notCovered])
    func `interfaces that are not known keep why`(reason: UnknownReason) async throws {
        let world = await Self.world()
        await world.provider.setFacts(of: NetworkMetrics.source, unknown: reason)
        await world.feed.open()
        await world.feed.show(.network)
        let model = try #require(Self.network(world.feed))
        #expect(model.ports == .unknown(reason))
    }

    // MARK: - No list

    /// The network dropdown lists no processes, so it neither watches the per-process sampler nor makes a list.
    @Test func `the network dropdown leaves the per-process sampler at its background rate`() async {
        let world = await Self.world()
        await world.processes.publish(SystemSnapshots.calmPass(at: Self.now))
        await world.feed.open()
        await world.feed.show(.network)
        await world.board.settle()
        #expect(!world.board.wanted.processes)
        #expect(await world.processes.watched.isEmpty)
        // Held while Glance is open, as for the others, so a dropdown with a list has a pass to show.
        #expect(world.holds.asked == [true])
    }

    // MARK: - States

    @Test func `before the network is read, nothing reads as zero, as offline or as no address`() async throws {
        let world = await Self.world(minute: false)
        await world.provider.setFacts(of: NetworkMetrics.source, unknown: .notReported)
        await world.feed.open()
        await world.feed.show(.network)
        let model = try #require(Self.network(world.feed))
        #expect(Self.metrics(model).allSatisfy { $0.state(at: Self.now) == .notReadYet })
        #expect(!model.isOffline)
        #expect(model.ports == .unknown(.notReported))
    }

    @Test func `nothing in the network dropdown is dated after now`() async throws {
        let world = await Self.world()
        await world.provider.record(SystemSample.wakeup(at: Self.now.addingTimeInterval(0.5), SystemValues(
            received: { _ in 9e9 }, sent: { _ in 9e9 }, connectivity: { _ in 0 }
        )))
        await world.feed.open()
        await world.feed.show(.network)
        let model = try #require(Self.network(world.feed))
        #expect(Self.metrics(model).allSatisfy { $0.series.points.allSatisfy { $0.time <= Self.now } })
        #expect(SystemDemoTests.reads(model.received, 4_200_000, at: Self.now))
        #expect(!model.isOffline)
    }
}
