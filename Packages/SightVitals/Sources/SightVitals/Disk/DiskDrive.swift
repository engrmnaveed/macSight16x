// SPDX-License-Identifier: Apache-2.0

import SightCore

/// A drive the disk activity source reads, with what its driver says about it.
public struct DiskDrive: Sendable, Codable, Equatable {
    /// The drive's BSD name, such as `disk0`, as `iostat` and `diskutil` show it. Untrusted. The system may give the
    /// name to another drive once this one is gone.
    public let name: ObservedString

    /// Where the drive is, as its driver reports it.
    public let location: Observed<DriveLocation>

    /// Whether the drive is virtual: a disk image or a RAM disk rather than hardware.
    public let isVirtual: Observed<Bool>

    /// Describes a drive.
    public init(name: ObservedString, location: Observed<DriveLocation>, isVirtual: Observed<Bool>) {
        self.name = name
        self.location = location
        self.isVirtual = isVirtual
    }

    /// The instance the drive's metrics are reported under.
    public var instance: MetricInstance {
        .named(name)
    }

    /// Whether the machine totals count this drive. A drive that says it is virtual is left out: reading a disk image
    /// also reads the drive that holds the image file, so counting both would count those bytes twice.
    public var isCountedInTotal: Bool {
        isVirtual != .known(true)
    }
}
