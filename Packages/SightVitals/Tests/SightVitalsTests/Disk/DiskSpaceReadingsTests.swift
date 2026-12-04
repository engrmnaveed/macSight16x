// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

struct DiskSpaceReadingsTests {
    typealias Fixtures = DiskFixtures

    /// Readings for a first read, when no volume holds a UUID yet.
    static func readings(_ volumes: [VolumeSnapshot.Volume]) -> MetricReadings {
        let snapshot = VolumeSnapshot(volumes: volumes)
        let instances = DiskSpaceReadings.instances(of: snapshot).instances
        let readings = DiskSpaceReadings.readings(from: snapshot, instances: instances)
        Fixtures.expectHonest(readings, DiskSpaceMetrics.coverage)
        return readings
    }

    static func volumes(_ volumes: [VolumeSnapshot.Volume]) -> [DiskVolume] {
        let snapshot = VolumeSnapshot(volumes: volumes)
        return DiskSpaceReadings.volumes(from: snapshot, instances: DiskSpaceReadings.instances(of: snapshot).instances)
    }

    static func reading(
        _ name: MetricName,
        _ instance: MetricInstance,
        in readings: MetricReadings
    ) -> Observed<Double>? {
        readings[MetricID(name, instance: instance)]
    }

    static func instances(in readings: MetricReadings) -> Set<MetricInstance?> {
        Set(readings.keys.map(\.instance))
    }

    static let startup = Fixtures.volume(
        "Startup",
        at: "/",
        uuid: Fixtures.startupUUID,
        total: 994_000_000_000,
        free: 400_000_000_000,
        available: 412_000_000_000,
        isStartup: true
    )

    @Test func `each local volume has its total, free, available and used space, in bytes`() {
        let readings = Self.readings([Self.startup])
        let instance = Fixtures.named(Fixtures.startupUUID)
        #expect(Self.reading(DiskSpaceMetrics.total, instance, in: readings) == .known(994e9))
        #expect(Self.reading(DiskSpaceMetrics.free, instance, in: readings) == .known(400e9))
        #expect(Self.reading(DiskSpaceMetrics.available, instance, in: readings) == .known(412e9))
        #expect(Self.reading(DiskSpaceMetrics.used, instance, in: readings) == .known(594e9))
        #expect(readings.count == 4)
    }

    @Test func `two volumes with the same name stay apart`() {
        let readings = Self.readings([
            Fixtures.volume("Backup", at: "/Volumes/Backup", uuid: Fixtures.backupUUID, free: 1),
            Fixtures.volume("Backup", at: "/Volumes/Backup 1", uuid: Fixtures.otherBackupUUID, free: 2),
        ])
        let first = Fixtures.named(Fixtures.backupUUID)
        let second = Fixtures.named(Fixtures.otherBackupUUID)
        #expect(Self.instances(in: readings) == [first, second])
        #expect(Self.reading(DiskSpaceMetrics.free, first, in: readings) == .known(1))
        #expect(Self.reading(DiskSpaceMetrics.free, second, in: readings) == .known(2))
    }

    @Test func `two volumes that share a UUID at the first read are both known by where they are mounted`() {
        let readings = Self.readings([
            Self.startup,
            Fixtures.volume("Copy", at: "/Volumes/Copy", uuid: Fixtures.backupUUID),
            Fixtures.volume("Copy", at: "/Volumes/Copy 1", uuid: Fixtures.backupUUID),
        ])
        #expect(Self.instances(in: readings) == [
            Fixtures.named(Fixtures.startupUUID), Fixtures.named("/Volumes/Copy"), Fixtures.named("/Volumes/Copy 1"),
        ])
    }

    @Test func `a volume already known under a UUID keeps it when another with the same UUID mounts`() {
        let original = Fixtures.volume("Copy", at: "/Volumes/Copy", uuid: Fixtures.backupUUID)
        let newcomer = Fixtures.volume("Copy", at: "/Volumes/Copy 1", uuid: Fixtures.backupUUID)
        let uuid = Fixtures.named(Fixtures.backupUUID)
        let newcomerPath = Fixtures.named("/Volumes/Copy 1")

        let first = DiskSpaceReadings.instances(of: VolumeSnapshot(volumes: [original]))
        #expect(first.instances == [uuid])
        let second = DiskSpaceReadings.instances(
            of: VolumeSnapshot(volumes: [original, newcomer]),
            holders: first.holders
        )
        #expect(second.instances == [uuid, newcomerPath])
        let third = DiskSpaceReadings.instances(
            of: VolumeSnapshot(volumes: [newcomer, original]),
            holders: second.holders
        )
        #expect(third.instances == [newcomerPath, uuid])
        // Once the original is gone, the other is the only volume with the UUID, and takes it.
        let fourth = DiskSpaceReadings.instances(of: VolumeSnapshot(volumes: [newcomer]), holders: third.holders)
        #expect(fourth.instances == [uuid])
    }

    @Test func `a volume with no UUID is known by where it is mounted`() {
        let readings = Self.readings([Fixtures.volume("Card", at: "/Volumes/Card", uuid: nil)])
        #expect(Self.instances(in: readings) == [Fixtures.named("/Volumes/Card")])
    }

    @Test func `a volume whose instance would repeat another's is left out`() {
        let snapshot = VolumeSnapshot(volumes: [
            Fixtures.volume("Card", at: "/Volumes/Card", free: 1),
            Fixtures.volume("Card", at: "/Volumes/Card", free: 2),
        ])
        #expect(DiskSpaceReadings.instances(of: snapshot).instances == [Fixtures.named("/Volumes/Card"), nil])
        let readings = Self.readings(snapshot.volumes)
        #expect(Self.reading(DiskSpaceMetrics.free, Fixtures.named("/Volumes/Card"), in: readings) == .known(1))
        #expect(Self.volumes(snapshot.volumes).count == 1)
    }

    @Test func `a volume that is not local is listed, but its space is not read`() {
        let share = Fixtures.networkVolume("Share", at: "/Volumes/Share")
        let readings = Self.readings([Self.startup, share])
        #expect(Self.instances(in: readings) == [Fixtures.named(Fixtures.startupUUID)])
        let volumes = Self.volumes([Self.startup, share])
        #expect(volumes.map(\.instance) == [Fixtures.named(Fixtures.startupUUID), Fixtures.named("/Volumes/Share")])
        #expect(volumes.map(\.isLocal) == [true, false])
    }

    @Test func `a volume that appears and one that disappears change only their own readings`() {
        let backup = Fixtures.volume("Backup", at: "/Volumes/Backup", uuid: Fixtures.backupUUID)
        let card = Fixtures.volume("Card", at: "/Volumes/Card")
        let before = Self.readings([Self.startup, backup])
        let after = Self.readings([Self.startup, card])
        let startup = Fixtures.named(Fixtures.startupUUID)
        #expect(Self.instances(in: before) == [startup, Fixtures.named(Fixtures.backupUUID)])
        #expect(Self.instances(in: after) == [startup, Fixtures.named("/Volumes/Card")])
        for name in DiskSpaceMetrics.all {
            #expect(Self.reading(name, startup, in: before) == Self.reading(name, startup, in: after))
        }
    }

    @Test func `missing figures are unknown, never zero`() {
        let readings = Self.readings([Fixtures.volume("Odd", at: "/Volumes/Odd", total: nil, free: 5, available: nil)])
        let instance = Fixtures.named("/Volumes/Odd")
        #expect(Self.reading(DiskSpaceMetrics.total, instance, in: readings) == .unknown(.notReported))
        #expect(Self.reading(DiskSpaceMetrics.free, instance, in: readings) == .known(5))
        #expect(Self.reading(DiskSpaceMetrics.available, instance, in: readings) == .unknown(.notReported))
        #expect(Self.reading(DiskSpaceMetrics.used, instance, in: readings) == .unknown(.notReported))
    }

    @Test func `a volume whose values could not be read at all has every figure unknown`() {
        let readings = Self.readings([
            Fixtures.volume("Odd", at: "/Volumes/Odd", total: nil, free: nil, available: nil),
        ])
        #expect(readings.count == 4)
        #expect(readings.values.allSatisfy { $0 == .unknown(.notReported) })
    }

    @Test(arguments: [
        (Int64(10), Int64(11), Int64(0)),
        (10, -1, 0),
        (-10, 5, 0),
        (-10, -20, -3),
    ])
    func `figures that contradict each other or cannot be true are not passed on`(
        total: Int64,
        free: Int64,
        available: Int64
    ) {
        let readings = Self.readings([
            Fixtures.volume("Odd", at: "/Volumes/Odd", total: total, free: free, available: available),
        ])
        let instance = Fixtures.named("/Volumes/Odd")
        #expect(Self.reading(DiskSpaceMetrics.used, instance, in: readings) == .unknown(.notReported))
        for name in DiskSpaceMetrics.all {
            if case let .known(value) = Self.reading(name, instance, in: readings) {
                #expect(value >= 0)
            }
        }
    }

    @Test func `a negative Finder figure is unknown, and the others stand`() {
        let readings = Self.readings([Fixtures.volume("Odd", at: "/Volumes/Odd", total: 10, free: 4, available: -3)])
        let instance = Fixtures.named("/Volumes/Odd")
        #expect(Self.reading(DiskSpaceMetrics.available, instance, in: readings) == .unknown(.notReported))
        #expect(Self.reading(DiskSpaceMetrics.used, instance, in: readings) == .known(6))
    }

    @Test func `volume facts carry the name, kind and instance of each volume`() {
        #expect(Self.volumes([Self.startup]) == [
            DiskVolume(
                instance: Fixtures.named(Fixtures.startupUUID),
                name: .known(ObservedString("Startup")),
                isStartup: .known(true),
                isInternal: .known(true),
                isRemovable: .known(false),
                isLocal: true
            ),
        ])
    }
}
