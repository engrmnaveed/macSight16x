// SPDX-License-Identifier: Apache-2.0

import SightCore

/// A mounted volume a person would recognize, with what the system says about it.
public struct DiskVolume: Sendable, Codable, Equatable {
    /// The instance the volume's space metrics are reported under.
    ///
    /// The volume's file-system UUID, which it keeps wherever and however often it is mounted, so two volumes with
    /// the same name stay apart and one volume keeps its history when it comes back under another path. A volume
    /// with no UUID, or one whose UUID another mounted volume shares, is known by where it is mounted instead.
    public let instance: MetricInstance

    /// The volume's name as Finder shows it. Untrusted. For a network volume, the last part of where it is mounted.
    public let name: Observed<ObservedString>

    /// Whether this is the volume the Mac started from.
    public let isStartup: Observed<Bool>

    /// Whether the volume is on a drive inside the Mac.
    public let isInternal: Observed<Bool>

    /// Whether the volume is on removable media, such as a memory card.
    public let isRemovable: Observed<Bool>

    /// Whether the volume is served over the network.
    public let isNetwork: Observed<Bool>

    /// Whether the space source reads this volume's space. False for a network volume, and for one it cannot tell
    /// is local, so a server that stops answering cannot hold up the other volumes.
    public let isSpaceRead: Bool

    /// Describes a volume.
    public init(
        instance: MetricInstance,
        name: Observed<ObservedString>,
        isStartup: Observed<Bool>,
        isInternal: Observed<Bool>,
        isRemovable: Observed<Bool>,
        isNetwork: Observed<Bool>,
        isSpaceRead: Bool
    ) {
        self.instance = instance
        self.name = name
        self.isStartup = isStartup
        self.isInternal = isInternal
        self.isRemovable = isRemovable
        self.isNetwork = isNetwork
        self.isSpaceRead = isSpaceRead
    }
}
