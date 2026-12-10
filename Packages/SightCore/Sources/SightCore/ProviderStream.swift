// SPDX-License-Identifier: Apache-2.0

// One of the words both sides of the provider seam share (docs/engineering/architecture.md §16).
// It is in SightCore because SightNet and SightActors both use it and neither may import the other.

/// What the stream contract of the connection and process providers fixes as a number
/// (docs/engineering/architecture.md §16.2).
public enum ProviderStream {
    /// The most events a provider holds for one subscriber that has not read them yet.
    ///
    /// What a subscriber that falls further behind receives, a gap with the reason `subscriberFellBehind`, a resync
    /// and the `resynchronized` marker, is the stream contract's: see `ConnectionProvider` and `ProcessProvider`.
    public static let bufferLimit = 8192

    /// The most open records one stream reports at a time: one buffer less the gap and the marker that bracket a
    /// resync, so a whole resync always fits one buffer. Beyond it a record waits, as the stream contract says.
    public static let openRecordLimit = bufferLimit - 2
}
