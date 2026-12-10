// SPDX-License-Identifier: Apache-2.0

// One of the words both sides of the provider seam share (docs/engineering/architecture.md §16).
// It is in SightCore because SightNet and SightActors both use it and neither may import the other.

/// What the stream contract of the connection and process providers fixes as a number
/// (docs/engineering/architecture.md §16.2).
public enum ProviderStream {
    /// The most events a provider holds for one subscriber that has not read them yet.
    ///
    /// A subscriber that falls further behind loses events. It then receives a `fellBehind` gap over the time it
    /// lost, then `appeared` again for everything still open, which it reads as an update.
    public static let bufferLimit = 8192

    /// The most open records one stream reports at a time: one buffer less the gap and the marker that bracket a
    /// resync, so a whole resync always fits one buffer. A provider that holds more counts them and leaves them out.
    public static let openRecordLimit = bufferLimit - 2
}
