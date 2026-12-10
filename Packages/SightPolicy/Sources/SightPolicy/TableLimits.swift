// SPDX-License-Identifier: Apache-2.0

/// The fixed sizes and limits of the decision table's encoded form, format version 1 (policy-engine §8.1).
///
/// The filter holds two tables while it swaps one for the other, so the total bounds both its memory and the time it
/// takes to read one. Each section also has its own cap (`TableSection.maximumCount`), checked before anything is
/// allocated for it.
public enum TableLimits {
    /// The format version this code writes and reads. Version 1 is fixed: a later change is a new version.
    public static let version: UInt16 = 1

    /// The most bytes a whole table may have: 4 MiB. Checked before anything else is read.
    public static let totalBytes = 4 * 1024 * 1024

    /// The bytes of the header.
    public static let headerBytes = 80

    /// The bytes of one entry of the directory that follows the header.
    public static let directoryEntryBytes = 12

    /// Where the first section starts: after the header and a directory of every section.
    public static let firstSectionOffset = headerBytes + TableSection.allCases.count * directoryEntryBytes

    /// The most port ranges one service may list besides 80 and 443.
    public static let portRangesPerService = 4

    /// The most enclosing sessions a session lists, as `SessionChain.limit`.
    public static let sessionsInChain = 4

    /// The actor index that stands for this Mac as a whole in the `knownNames` and `knownAddresses` sections.
    public static let wholeMac = UInt32.max
}
