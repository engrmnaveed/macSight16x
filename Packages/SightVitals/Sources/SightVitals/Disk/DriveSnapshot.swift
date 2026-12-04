// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What one read of the block storage drivers found: each drive that has media, with its byte counters.
struct DriveSnapshot: Sendable, Equatable {
    /// One drive as read.
    struct Drive: Sendable, Equatable {
        /// The BSD name of the drive's whole-disk media, such as `disk0`. Untrusted.
        let name: ObservedString

        /// The driver's registry entry ID. It changes when a drive goes and another comes, even under the same name,
        /// so counters are compared only between reads of the same driver.
        let registryID: UInt64

        /// Where the drive is, as its driver reports it.
        let location: Observed<DriveLocation>

        /// Whether the drive says it is virtual: a disk image or a RAM disk.
        let isVirtual: Observed<Bool>

        /// Bytes read since the driver started, or `nil` when its statistics did not include them.
        let bytesRead: UInt64?

        /// Bytes written since the driver started, or `nil` when its statistics did not include them.
        let bytesWritten: UInt64?
    }

    /// Each drive, in the order the registry listed them.
    let drives: [Drive]
}
