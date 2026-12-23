// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals
import Synchronization
import Testing

/// Each source's facts, read through the protocol as the sampler reads them, and the note a source leaves when its
/// facts change. Everything comes from fixtures: names and addresses are made up, the addresses from the blocks kept
/// for documentation.
@Suite(.timeLimit(.minutes(10)))
struct SourceFactsTests {
    typealias Readers = NetworkSourceReadersTests
    typealias Fixture = NetworkFixtures

    static let charging = BatteryFixtures.snapshot([BatteryFixtures.charging])

    @Test func `every source's facts are its own type, read through the protocol, and the battery has none`(
    ) async throws {
        let network = StandInNetworkReaders(Readers.interfaces)
        let sources: [any MetricSource] = await [
            CPUSource(),
            MemorySourceTests.source(),
            PowerSource(reads: ScriptedPowerSources(Self.charging).read),
            DiskSpaceSource(reader: { _ throws(SampleFailure) in DiskSpaceSourceTests.snapshot }),
            DiskIOSource { () throws(SampleFailure) in DriveSnapshot(drives: [DiskFixtures.drive("disk0")]) },
            NetworkSource(readers: network.readers),
            FanSourceTests.found().0,
        ]
        for source in sources {
            let facts = try #require(try await source.readFacts(), "\(source.id.text)")
            #expect(type(of: facts).source == source.id)
        }
        let battery: any MetricSource = BatterySource(reads: ScriptedPowerSources(Self.charging).read)
        #expect(try await battery.readFacts() == nil)
    }

    @Test func `the power source notes a change of facts when the adapter goes, and not on its first read`(
    ) async throws {
        let unplugged = BatteryFixtures.snapshot([BatteryFixtures.full], providing: "Battery Power", adapter: nil)
        let power = PowerSource(reads: ScriptedPowerSources(Self.charging, Self.charging, unplugged).read)
        let line = SourceRequestLine()
        await power.connect(SourceRequests(of: PowerMetric.source, on: line))
        for expected in [Set<MetricSourceID>(), [], [PowerMetric.source]] {
            _ = try await power.sample(context: BatterySourceTests.context)
            #expect(line.take().factsChanged == expected)
        }
    }

    @Test func `the disk sources note a change of facts when a drive or a volume comes, even in the next run`(
    ) async throws {
        let drives = Mutex([DiskFixtures.drive("disk0")])
        let diskIO = DiskIOSource { () throws(SampleFailure) in DriveSnapshot(drives: drives.withLock { $0 }) }
        let volumes = Mutex(DiskSpaceSourceTests.snapshot)
        let space = DiskSpaceSource(reader: { _ throws(SampleFailure) in volumes.withLock { $0 } })
        let line = SourceRequestLine()
        await diskIO.connect(SourceRequests(of: DiskIOMetrics.source, on: line))
        await space.connect(SourceRequests(of: DiskSpaceMetrics.source, on: line))

        _ = try await diskIO.sample(context: DiskFixtures.context(after: nil))
        _ = try await space.sample(context: DiskFixtures.context(after: nil))
        _ = try await diskIO.sample(context: DiskFixtures.context(after: 1))
        _ = try await space.sample(context: DiskFixtures.context(after: 1))
        #expect(line.take().factsChanged.isEmpty)

        // What the reads saw is kept when the next run connects the sources, so its first read finds the change.
        let nextRun = SourceRequestLine()
        await diskIO.connect(SourceRequests(of: DiskIOMetrics.source, on: nextRun))
        await space.connect(SourceRequests(of: DiskSpaceMetrics.source, on: nextRun))
        drives.withLock { $0.append(DiskFixtures.drive("disk4", id: 4)) }
        volumes.withLock { snapshot in
            snapshot = VolumeSnapshot(volumes: snapshot.volumes + [
                DiskFixtures.volume("Archive", at: "/Volumes/Archive", uuid: DiskFixtures.backupUUID),
            ])
        }
        _ = try await diskIO.sample(context: DiskFixtures.context(after: nil))
        _ = try await space.sample(context: DiskFixtures.context(after: nil))
        #expect(nextRun.take().factsChanged == [DiskIOMetrics.source, DiskSpaceMetrics.source])
    }

    @Test func `the disk sources note no change of facts when the same drives or volumes come in another order`(
    ) async throws {
        let listed = [DiskFixtures.drive("disk0"), DiskFixtures.drive("disk4", id: 4)]
        let drives = Mutex(listed)
        let diskIO = DiskIOSource { () throws(SampleFailure) in DriveSnapshot(drives: drives.withLock { $0 }) }
        let mounted = DiskSpaceSourceTests.snapshot.volumes + [
            DiskFixtures.volume("Archive", at: "/Volumes/Archive", uuid: DiskFixtures.backupUUID),
        ]
        let volumes = Mutex(VolumeSnapshot(volumes: mounted))
        let space = DiskSpaceSource(reader: { _ throws(SampleFailure) in volumes.withLock { $0 } })
        let line = SourceRequestLine()
        await diskIO.connect(SourceRequests(of: DiskIOMetrics.source, on: line))
        await space.connect(SourceRequests(of: DiskSpaceMetrics.source, on: line))
        _ = try await diskIO.sample(context: DiskFixtures.context(after: nil))
        _ = try await space.sample(context: DiskFixtures.context(after: nil))

        drives.withLock { $0 = listed.reversed() }
        volumes.withLock { $0 = VolumeSnapshot(volumes: mounted.reversed()) }
        _ = try await diskIO.sample(context: DiskFixtures.context(after: 1))
        _ = try await space.sample(context: DiskFixtures.context(after: 1))
        #expect(line.take().factsChanged.isEmpty)
    }

    @Test func `the network source notes a change of facts when an interface goes, or the kinds are answered`(
    ) async throws {
        let readers = StandInNetworkReaders(Readers.interfaces)
        let network = NetworkSource(readers: readers.readers)
        let line = SourceRequestLine()
        await network.connect(SourceRequests(of: NetworkMetrics.source, on: line))
        _ = try await Readers.sample(network, Readers.first)
        #expect(line.take().factsChanged.isEmpty)

        // System Configuration answers about the interfaces' kinds: the facts may have changed.
        readers.answer(Readers.wifiAndWired)
        await network.waitForKinds()
        #expect(line.take().factsChanged == [NetworkMetrics.source])

        // An interface goes.
        readers.set(Array(Readers.interfaces.dropLast()))
        _ = try await Readers.sample(network, Readers.after(1))
        #expect(line.take().factsChanged == [NetworkMetrics.source])
    }

    @Test func `the network source notes a change of facts when an interface goes down or comes up`() async throws {
        let readers = StandInNetworkReaders(Readers.interfaces)
        let network = NetworkSource(readers: readers.readers)
        let line = SourceRequestLine()
        await network.connect(SourceRequests(of: NetworkMetrics.source, on: line))
        _ = try await Readers.sample(network, Readers.first)
        readers.answer(Readers.wifiAndWired)
        await network.waitForKinds()
        _ = line.take()

        let down = [
            Fixture.interface("lo0", linkType: IFT_LOOP, received: 7000, sent: 7000),
            Fixture.interface("en0", received: 1000, sent: 400),
            Fixture.interface("en7", received: 500, sent: 100, isUp: false),
        ]
        for (interfaces, changed) in [(down, true), (down, false), (Readers.interfaces, true)] {
            readers.set(interfaces)
            _ = try await Readers.sample(network, Readers.after(1))
            #expect(line.take().factsChanged == (changed ? [NetworkMetrics.source] : []))
        }
    }

    @Test func `a volume a facts read already listed is no change of facts at the next read`() async throws {
        let archive = DiskFixtures.volume("Archive", at: "/Volumes/Archive", uuid: DiskFixtures.backupUUID)
        let volumes = Mutex(DiskSpaceSourceTests.snapshot)
        let space = DiskSpaceSource(reader: { _ throws(SampleFailure) in volumes.withLock { $0 } })
        let line = SourceRequestLine()
        await space.connect(SourceRequests(of: DiskSpaceMetrics.source, on: line))
        _ = try await space.sample(context: DiskFixtures.context(after: nil))

        // A volume is mounted, and an event has the sampler read the facts before the next read: they list it.
        volumes.withLock { $0 = VolumeSnapshot(volumes: $0.volumes + [archive]) }
        let facts = try #require(try await space.readFacts() as? DiskSpaceFacts)
        #expect(facts.volumes.count == 2)
        _ = try await space.sample(context: DiskFixtures.context(after: 1))
        #expect(line.take().factsChanged.isEmpty)

        // A change no facts read has seen is still one.
        volumes.withLock { $0 = DiskSpaceSourceTests.snapshot }
        _ = try await space.sample(context: DiskFixtures.context(after: 1))
        #expect(line.take().factsChanged == [DiskSpaceMetrics.source])
    }

    @Test func `an interface a facts read already listed is no change of facts at the next read`() async throws {
        let readers = StandInNetworkReaders(Readers.interfaces)
        let network = NetworkSource(readers: readers.readers)
        let line = SourceRequestLine()
        await network.connect(SourceRequests(of: NetworkMetrics.source, on: line))
        _ = try await Readers.sample(network, Readers.first)
        readers.answer(Readers.wifiAndWired)
        await network.waitForKinds()
        _ = line.take()

        // An interface goes down, and a change of path has the sampler read the facts before the next read.
        let down = [
            Fixture.interface("lo0", linkType: IFT_LOOP, received: 7000, sent: 7000),
            Fixture.interface("en0", received: 1000, sent: 400),
            Fixture.interface("en7", received: 500, sent: 100, isUp: false),
        ]
        readers.set(down)
        let facts = try #require(try await network.readFacts() as? NetworkFacts)
        #expect(facts.interfaces.first { $0.name == ObservedString("en7") }?.isUp == false)
        _ = try await Readers.sample(network, Readers.after(1))
        #expect(line.take().factsChanged.isEmpty)

        // A change no facts read has seen is still one.
        readers.set(Readers.interfaces)
        _ = try await Readers.sample(network, Readers.after(1))
        #expect(line.take().factsChanged == [NetworkMetrics.source])
    }

    /// Whether values of a type can be encoded.
    static func isEncodable(_ type: Any.Type) -> Bool {
        type is any Encodable.Type
    }

    @Test func `facts decode, as demo mode loads them, and need not encode: the sampler's lists do not`() throws {
        // The stand-in conforms to nothing but `VitalsFacts`, so it is encodable only if the protocol asks for it.
        let decodeOnly: [any VitalsFacts.Type] = [
            StandInFacts.self,
            DiskSpaceFacts.self,
            DiskIOFacts.self,
            NetworkFacts.self,
            FanFacts.self,
        ]
        for type in decodeOnly {
            #expect(!Self.isEncodable(type), "\(type)")
        }
        let decoded = try Coding.decode(StandInFacts.self, fromJSON: #"""
        {"count":3,"label":{"text":"Made-up Label","truncated":false}}
        """#)
        #expect(decoded == StandInFacts(count: 3))
    }

    @Test func `facts print no names and no addresses`() async throws {
        let volume = DiskFixtures.volume("Holiday Photos", at: "/Volumes/Holiday Photos", uuid: DiskFixtures.backupUUID)
        let space = DiskSpaceSource(reader: { _ throws(SampleFailure) in VolumeSnapshot(volumes: [volume]) })
        let volumes = try #require(try await space.readFacts())
        let drives = DiskIOFacts(drives: [
            DiskDrive(name: ObservedString("TESTDRIVE7"), location: .known(.external), isVirtual: .known(false)),
        ])
        let interfaces = NetworkFacts(interfaces: [
            NetworkInterfaceFacts(
                name: ObservedString("testif7"),
                kind: .known(.wired),
                isUp: true,
                ipv4Addresses: [NetworkAddress("192.0.2.7")],
                ipv6Addresses: [NetworkAddress("2001:db8::7")]
            ),
        ])
        let cases: [(any VitalsFacts, [String])] = [
            (volumes, ["Holiday Photos", DiskFixtures.backupUUID]),
            (drives, ["TESTDRIVE7"]),
            (interfaces, ["testif7", "192.0.2.7", "2001:db8::7"]),
        ]
        for (facts, observed) in cases {
            for text in [String(describing: facts), String(reflecting: facts), "\(facts)"] {
                for name in observed {
                    #expect(!text.contains(name), "\(type(of: facts))")
                }
            }
        }
    }
}
