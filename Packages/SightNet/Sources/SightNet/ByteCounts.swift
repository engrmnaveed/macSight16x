// SPDX-License-Identifier: Apache-2.0

/// How much a connection has carried so far, as a provider counted it.
///
/// There is no empty or zero value to start from. A provider that has no counts reports the fact as unknown.
public struct ByteCounts: Sendable, Codable, Hashable {
    /// Bytes the process on this Mac sent.
    public var sent: UInt64

    /// Bytes the process on this Mac received.
    public var received: UInt64

    /// Makes counts from the two totals a provider reported.
    public init(sent: UInt64, received: UInt64) {
        self.sent = sent
        self.received = received
    }
}
