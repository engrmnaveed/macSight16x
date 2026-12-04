// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What one read of the mounted volumes found, in the order the system listed them.
struct VolumeSnapshot: Sendable, Equatable {
    /// One mounted volume as read.
    struct Volume: Sendable, Equatable {
        /// Where the volume is mounted. Untrusted.
        let mountPath: ObservedString

        /// The file system's UUID in its usual form, or `nil` when the system reported none that parses as a UUID.
        let uuid: ObservedString?

        /// The name Finder shows.
        let name: Observed<ObservedString>

        /// Whether the Mac started from this volume.
        let isStartup: Observed<Bool>

        /// Whether the volume is on a drive inside the Mac.
        let isInternal: Observed<Bool>

        /// Whether the volume is on removable media.
        let isRemovable: Observed<Bool>

        /// Whether the kernel marks the volume local (`MNT_LOCAL`). Nothing else is asked of a volume that is not.
        let isLocal: Bool

        /// The space figures, or `nil` when space was not read for this volume: a volume that is not local, or a
        /// read that asked only for facts.
        let space: Space?
    }

    /// Space figures in bytes, as the system reported them. `nil` for a figure it did not report.
    struct Space: Sendable, Equatable {
        /// `volumeTotalCapacityKey`.
        let total: Int64?
        /// `volumeAvailableCapacityKey`.
        let free: Int64?
        /// `volumeAvailableCapacityForImportantUsageKey`.
        let available: Int64?
    }

    /// Each volume, in the order the system listed them.
    let volumes: [Volume]
}
