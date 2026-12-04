// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Turns two reads of the block storage drivers into disk activity readings. Makes no system calls.
enum DiskIOReadings {
    /// Readings for every drive in `current`, and the machine totals.
    ///
    /// A drive's rate is its counter's change since `previous`, divided by `elapsed`. It is unknown when there is no
    /// previous read or no elapsed time (the first read, or something came between the two), when the drive was not
    /// there before or is another drive under the same name, or when a counter is missing or went backwards. The
    /// totals are known only when the same counted drives were there both times and every one of their rates is.
    static func readings(previous: DriveSnapshot?, current: DriveSnapshot, elapsed: Duration?) -> MetricReadings {
        let seconds = elapsed.map { $0 / .seconds(1) }.flatMap { $0 > 0 ? $0 : nil }
        let earlier = Dictionary(
            unique(previous?.drives ?? []).map { ($0.name, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var readings: MetricReadings = [:]
        var countedReads: [Observed<Double>] = []
        var countedWrites: [Observed<Double>] = []

        for drive in unique(current.drives) {
            let before = earlier[drive.name].flatMap { $0.registryID == drive.registryID ? $0 : nil }
            let readRate = rate(from: before?.bytesRead, to: drive.bytesRead, over: seconds)
            let writeRate = rate(from: before?.bytesWritten, to: drive.bytesWritten, over: seconds)
            let instance = MetricInstance.named(drive.name)
            readings[MetricID(DiskIOMetrics.driveReadRate, instance: instance)] = readRate
            readings[MetricID(DiskIOMetrics.driveWriteRate, instance: instance)] = writeRate
            readings[MetricID(DiskIOMetrics.driveBytesRead, instance: instance)] = counter(drive.bytesRead)
            readings[MetricID(DiskIOMetrics.driveBytesWritten, instance: instance)] = counter(drive.bytesWritten)
            if isCounted(drive) {
                countedReads.append(readRate)
                countedWrites.append(writeRate)
            }
        }

        let sameDrives = !countedReads.isEmpty && countedKeys(previous) == countedKeys(current)
        readings[MetricID(DiskIOMetrics.readRate)] = sameDrives ? sum(countedReads) : .unknown(.notReported)
        readings[MetricID(DiskIOMetrics.writeRate)] = sameDrives ? sum(countedWrites) : .unknown(.notReported)
        return readings
    }

    /// What the read says about each drive, in the registry's order.
    static func drives(in snapshot: DriveSnapshot) -> [DiskDrive] {
        unique(snapshot.drives).map { DiskDrive(name: $0.name, location: $0.location, isVirtual: $0.isVirtual) }
    }

    /// The drives in order, keeping only the first of any that share a name, so no reading stands for two drives.
    private static func unique(_ drives: [DriveSnapshot.Drive]) -> [DriveSnapshot.Drive] {
        var seen: Set<ObservedString> = []
        return drives.filter { seen.insert($0.name).inserted }
    }

    /// The drives a snapshot counts in the totals, each told apart from a later drive that takes its name. Empty for
    /// no snapshot.
    private static func countedKeys(_ snapshot: DriveSnapshot?) -> Set<DriveKey> {
        Set(unique(snapshot?.drives ?? []).filter(isCounted).map { DriveKey(name: $0.name, registryID: $0.registryID) })
    }

    private static func isCounted(_ drive: DriveSnapshot.Drive) -> Bool {
        drive.isVirtual != .known(true)
    }

    private static func rate(from earlier: UInt64?, to later: UInt64?, over seconds: Double?) -> Observed<Double> {
        guard let earlier, let later, let seconds, later >= earlier else { return .unknown(.notReported) }
        return .known(Double(later - earlier) / seconds)
    }

    private static func counter(_ value: UInt64?) -> Observed<Double> {
        value.map { .known(Double($0)) } ?? .unknown(.notReported)
    }

    /// The sum of rates, or unknown if any of them is.
    private static func sum(_ rates: [Observed<Double>]) -> Observed<Double> {
        var total = 0.0
        for rate in rates {
            guard case let .known(value) = rate else { return .unknown(.notReported) }
            total += value
        }
        return .known(total)
    }

    /// A drive's name and driver, so a later drive that takes the name is a different drive.
    private struct DriveKey: Hashable {
        let name: ObservedString
        let registryID: UInt64
    }
}
