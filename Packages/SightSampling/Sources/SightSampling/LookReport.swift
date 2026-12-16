// SPDX-License-Identifier: Apache-2.0

/// What one completed look did, in counts only: for the provider's measurements.
public struct LookReport: Sendable, Equatable {
    /// Whether it read every process whole.
    public var wasWholeScan: Bool
    /// How many processes the list held.
    public var processesListed: Int
    /// How many of them it read whole.
    public var readWhole: Int
    /// How many a comparison found unchanged.
    public var unchanged: Int
    /// How many socket records of every family it read.
    public var socketsRead: Int
    /// How many of them did not check out and were passed over.
    public var socketsUnclassified: Int
    /// How many events it gave each stream.
    public var processEvents: Int
    public var connectionEvents: Int
    /// How many signature checks it asked for.
    public var signingRequests: Int
    /// The pass's counts.
    public var counts: LookCounts?
}
