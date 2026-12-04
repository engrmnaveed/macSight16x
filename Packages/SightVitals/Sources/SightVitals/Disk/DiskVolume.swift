// SPDX-License-Identifier: Apache-2.0

import SightCore

/// A mounted volume a person would recognize, with what the system says about it.
public struct DiskVolume: Sendable, Codable, Equatable {
    /// The instance the volume's space metrics are reported under.
    ///
    /// The volume's file-system UUID, which it keeps wherever and however often it is mounted, so two volumes with
    /// the same name stay apart and one volume keeps its history when it comes back under another path. A volume
    /// with no UUID is known by where it is mounted. When two mounted volumes share a UUID, the one already known
    /// under it keeps it and the other is known by where it is mounted.
    public let instance: MetricInstance

    /// The volume's name as Finder shows it. Untrusted. For a volume that is not local, the last part of where it is
    /// mounted.
    public let name: Observed<ObservedString>

    /// Whether this is the volume the Mac started from.
    public let isStartup: Observed<Bool>

    /// Whether the volume is on a drive inside the Mac.
    public let isInternal: Observed<Bool>

    /// Whether the volume is on removable media, such as a memory card.
    public let isRemovable: Observed<Bool>

    /// Whether the kernel marks the volume local. Space is read only for a local volume, and nothing at all is asked
    /// of one that is not, so a network server that stops answering cannot hold up the others. Not local usually
    /// means a network share, but not always.
    public let isLocal: Bool

    /// Describes a volume.
    public init(
        instance: MetricInstance,
        name: Observed<ObservedString>,
        isStartup: Observed<Bool>,
        isInternal: Observed<Bool>,
        isRemovable: Observed<Bool>,
        isLocal: Bool
    ) {
        self.instance = instance
        self.name = name
        self.isStartup = isStartup
        self.isInternal = isInternal
        self.isRemovable = isRemovable
        self.isLocal = isLocal
    }
}
