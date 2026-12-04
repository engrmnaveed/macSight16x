// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

struct DiskIOReadingsTests {
    typealias Fixtures = DiskFixtures
    static let megabyte = DiskFixtures.megabyte

    static func readings(
        _ previous: [DriveSnapshot.Drive]?,
        _ current: [DriveSnapshot.Drive],
        after seconds: Int64? = 2
    ) -> MetricReadings {
        let readings = DiskIOReadings.readings(
            previous: previous.map(DriveSnapshot.init(drives:)),
            current: DriveSnapshot(drives: current),
            elapsed: seconds.map { .seconds($0) }
        )
        Fixtures.expectHonest(readings, DiskIOMetrics.coverage)
        return readings
    }

    static func driveReading(_ name: MetricName, _ drive: String, in readings: MetricReadings) -> Observed<Double>? {
        readings[MetricID(name, instance: Fixtures.named(drive))]
    }

    static func total(_ name: MetricName, in readings: MetricReadings) -> Observed<Double>? {
        readings[MetricID(name)]
    }

    @Test func `rates are each counter's change over the time between reads, and the total is their sum`() {
        let before = [
            Fixtures.drive("disk0", id: 10, read: 1000 * Self.megabyte, written: 500 * Self.megabyte),
            Fixtures.drive("disk8", id: 20, read: 40 * Self.megabyte, written: 0),
        ]
        let after = [
            Fixtures.drive("disk0", id: 10, read: 1100 * Self.megabyte, written: 520 * Self.megabyte),
            Fixtures.drive("disk8", id: 20, read: 50 * Self.megabyte, written: 6 * Self.megabyte),
        ]
        let readings = Self.readings(before, after, after: 2)

        #expect(Self.driveReading(DiskIOMetrics.driveReadRate, "disk0", in: readings) == .known(50e6))
        #expect(Self.driveReading(DiskIOMetrics.driveWriteRate, "disk0", in: readings) == .known(10e6))
        #expect(Self.driveReading(DiskIOMetrics.driveReadRate, "disk8", in: readings) == .known(5e6))
        #expect(Self.driveReading(DiskIOMetrics.driveWriteRate, "disk8", in: readings) == .known(3e6))
        #expect(Self.driveReading(DiskIOMetrics.driveBytesRead, "disk0", in: readings) == .known(1100e6))
        #expect(Self.driveReading(DiskIOMetrics.driveBytesWritten, "disk8", in: readings) == .known(6e6))
        #expect(Self.total(DiskIOMetrics.readRate, in: readings) == .known(55e6))
        #expect(Self.total(DiskIOMetrics.writeRate, in: readings) == .known(13e6))
        #expect(readings.count == 2 * 4 + 2)
    }

    @Test func `the first read has counters but no rates`() {
        let readings = Self.readings(nil, [Fixtures.drive("disk0", read: 7, written: 9)], after: nil)
        #expect(Self.driveReading(DiskIOMetrics.driveBytesRead, "disk0", in: readings) == .known(7))
        #expect(Self.driveReading(DiskIOMetrics.driveBytesWritten, "disk0", in: readings) == .known(9))
        #expect(Self.driveReading(DiskIOMetrics.driveReadRate, "disk0", in: readings) == .unknown(.notReported))
        #expect(Self.driveReading(DiskIOMetrics.driveWriteRate, "disk0", in: readings) == .unknown(.notReported))
        #expect(Self.total(DiskIOMetrics.readRate, in: readings) == .unknown(.notReported))
        #expect(Self.total(DiskIOMetrics.writeRate, in: readings) == .unknown(.notReported))
    }

    @Test(arguments: [nil, 0] as [Int64?])
    func `a hole before the read leaves every rate unknown, never an average across it`(seconds: Int64?) {
        let readings = Self.readings(
            [Fixtures.drive("disk0", read: 0, written: 0)],
            [Fixtures.drive("disk0", read: 900, written: 900)],
            after: seconds
        )
        #expect(Self.driveReading(DiskIOMetrics.driveReadRate, "disk0", in: readings) == .unknown(.notReported))
        #expect(Self.driveReading(DiskIOMetrics.driveWriteRate, "disk0", in: readings) == .unknown(.notReported))
        #expect(Self.total(DiskIOMetrics.readRate, in: readings) == .unknown(.notReported))
        #expect(Self.driveReading(DiskIOMetrics.driveBytesRead, "disk0", in: readings) == .known(900))
    }

    @Test func `a counter that went backwards leaves its rate and the total unknown`() {
        let readings = Self.readings(
            [Fixtures.drive("disk0", read: 900, written: 100), Fixtures.drive("disk8", id: 2, read: 0, written: 0)],
            [Fixtures.drive("disk0", read: 100, written: 300), Fixtures.drive("disk8", id: 2, read: 20, written: 0)]
        )
        #expect(Self.driveReading(DiskIOMetrics.driveReadRate, "disk0", in: readings) == .unknown(.notReported))
        #expect(Self.driveReading(DiskIOMetrics.driveWriteRate, "disk0", in: readings) == .known(100))
        #expect(Self.driveReading(DiskIOMetrics.driveReadRate, "disk8", in: readings) == .known(10))
        #expect(Self.total(DiskIOMetrics.readRate, in: readings) == .unknown(.notReported))
        #expect(Self.total(DiskIOMetrics.writeRate, in: readings) == .known(100))
    }

    @Test func `a counter that wrapped past the top of its range reads as one that went backwards`() {
        let readings = Self.readings(
            [Fixtures.drive("disk0", read: UInt64.max - 10)],
            [Fixtures.drive("disk0", read: 5)]
        )
        #expect(Self.driveReading(DiskIOMetrics.driveReadRate, "disk0", in: readings) == .unknown(.notReported))
    }

    @Test func `a drive that appears has no rate yet, and the total waits for the next read`() {
        let readings = Self.readings(
            [Fixtures.drive("disk0", read: 0)],
            [Fixtures.drive("disk0", read: 200), Fixtures.drive("disk8", id: 2, read: 5000)]
        )
        #expect(Self.driveReading(DiskIOMetrics.driveReadRate, "disk0", in: readings) == .known(100))
        #expect(Self.driveReading(DiskIOMetrics.driveReadRate, "disk8", in: readings) == .unknown(.notReported))
        #expect(Self.driveReading(DiskIOMetrics.driveBytesRead, "disk8", in: readings) == .known(5000))
        #expect(Self.total(DiskIOMetrics.readRate, in: readings) == .unknown(.notReported))
    }

    @Test func `a drive that disappears takes its readings with it, and the total waits for the next read`() {
        let readings = Self.readings(
            [Fixtures.drive("disk0", read: 0), Fixtures.drive("disk8", id: 2, read: 0)],
            [Fixtures.drive("disk0", read: 200)]
        )
        #expect(Self.driveReading(DiskIOMetrics.driveReadRate, "disk0", in: readings) == .known(100))
        #expect(Self.driveReading(DiskIOMetrics.driveBytesRead, "disk8", in: readings) == nil)
        #expect(Self.driveReading(DiskIOMetrics.driveReadRate, "disk8", in: readings) == nil)
        #expect(Self.total(DiskIOMetrics.readRate, in: readings) == .unknown(.notReported))
    }

    @Test func `another drive that takes a name is a new drive, not a counter that jumped`() {
        let readings = Self.readings(
            [Fixtures.drive("disk8", id: 2, read: 100)],
            [Fixtures.drive("disk8", id: 3, read: 900)]
        )
        #expect(Self.driveReading(DiskIOMetrics.driveReadRate, "disk8", in: readings) == .unknown(.notReported))
        #expect(Self.driveReading(DiskIOMetrics.driveBytesRead, "disk8", in: readings) == .known(900))
        #expect(Self.total(DiskIOMetrics.readRate, in: readings) == .unknown(.notReported))
    }

    @Test func `a drive with no statistics has unknown counters and rates, and so does the total`() {
        let readings = Self.readings(
            [Fixtures.drive("disk0", read: 0, written: 0), Fixtures.drive("disk8", id: 2, read: nil, written: nil)],
            [Fixtures.drive("disk0", read: 200, written: 0), Fixtures.drive("disk8", id: 2, read: nil, written: nil)]
        )
        #expect(Self.driveReading(DiskIOMetrics.driveBytesRead, "disk8", in: readings) == .unknown(.notReported))
        #expect(Self.driveReading(DiskIOMetrics.driveBytesWritten, "disk8", in: readings) == .unknown(.notReported))
        #expect(Self.driveReading(DiskIOMetrics.driveReadRate, "disk8", in: readings) == .unknown(.notReported))
        #expect(Self.driveReading(DiskIOMetrics.driveReadRate, "disk0", in: readings) == .known(100))
        #expect(Self.total(DiskIOMetrics.readRate, in: readings) == .unknown(.notReported))
    }

    @Test func `a disk image has its own rates but is left out of the total`() {
        let readings = Self.readings(
            [Fixtures.drive("disk0", read: 0), Fixtures.diskImage("disk4", id: 4, read: 0)],
            [Fixtures.drive("disk0", read: 200), Fixtures.diskImage("disk4", id: 4, read: 600)]
        )
        #expect(Self.driveReading(DiskIOMetrics.driveReadRate, "disk4", in: readings) == .known(300))
        #expect(Self.total(DiskIOMetrics.readRate, in: readings) == .known(100))
    }

    @Test func `a disk image that comes or goes does not hold up the total`() {
        let readings = Self.readings(
            [Fixtures.drive("disk0", read: 0)],
            [Fixtures.drive("disk0", read: 200), Fixtures.diskImage("disk4", id: 4, read: 600)]
        )
        #expect(Self.total(DiskIOMetrics.readRate, in: readings) == .known(100))
    }

    @Test func `a drive that does not say whether it is virtual is counted`() {
        let unsure = Observed<Bool>.unknown(.notReported)
        let readings = Self.readings(
            [Fixtures.drive("disk0", read: 0), Fixtures.drive("disk8", id: 2, read: 0, isVirtual: unsure)],
            [Fixtures.drive("disk0", read: 200), Fixtures.drive("disk8", id: 2, read: 400, isVirtual: unsure)]
        )
        #expect(Self.total(DiskIOMetrics.readRate, in: readings) == .known(300))
    }

    @Test func `with no drive to count, the total is unknown rather than zero`() {
        let readings = Self.readings(
            [Fixtures.diskImage("disk4", id: 4, read: 0)],
            [Fixtures.diskImage("disk4", id: 4, read: 600)]
        )
        #expect(Self.total(DiskIOMetrics.readRate, in: readings) == .unknown(.notReported))
        #expect(Self.readings([], []).values.allSatisfy { $0 == .unknown(.notReported) })
    }

    @Test func `of two drives with one name, the first is kept and the second never reported`() {
        let readings = Self.readings(
            [Fixtures.drive("disk0", id: 1, read: 0), Fixtures.drive("disk0", id: 2, read: 0)],
            [Fixtures.drive("disk0", id: 1, read: 200), Fixtures.drive("disk0", id: 2, read: 9000)]
        )
        #expect(Self.driveReading(DiskIOMetrics.driveReadRate, "disk0", in: readings) == .known(100))
        #expect(Self.total(DiskIOMetrics.readRate, in: readings) == .known(100))
        let drives = DiskIOReadings.drives(in: DriveSnapshot(drives: [
            Fixtures.drive("disk0", id: 1), Fixtures.drive("disk0", id: 2), Fixtures.diskImage("disk4", id: 4, read: 0),
        ]))
        #expect(drives.map(\.name) == [ObservedString("disk0"), ObservedString("disk4")])
    }

    @Test func `drive facts say where each drive is and whether the total counts it`() {
        let drives = DiskIOReadings.drives(in: DriveSnapshot(drives: [
            Fixtures.drive("disk0", location: .known(.builtIn)),
            Fixtures.drive("disk8", id: 2, location: .known(.external)),
            Fixtures.diskImage("disk4", id: 4, read: 0),
        ]))
        #expect(drives.map(\.location) == [.known(.builtIn), .known(.external), .unknown(.notReported)])
        #expect(drives.map(\.isCountedInTotal) == [true, true, false])
        #expect(drives.map(\.instance) == [Fixtures.named("disk0"), Fixtures.named("disk8"), Fixtures.named("disk4")])
    }

    @Test(arguments: [
        ("Internal", DriveLocation.builtIn),
        ("External", .external),
        ("Internal/External", .builtInOrExternal),
        ("File", .file),
        ("RAM", .memory),
    ])
    func `each location the header defines is understood`(value: String, location: DriveLocation) {
        #expect(DriveLocation(registryValue: value) == location)
    }

    @Test func `a location the header does not define is not guessed`() {
        #expect(DriveLocation(registryValue: "Somewhere") == nil)
        #expect(DriveLocation(registryValue: "internal") == nil)
    }
}
