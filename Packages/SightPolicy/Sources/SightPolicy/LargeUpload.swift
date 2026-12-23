// SPDX-License-Identifier: Apache-2.0

/// An upload that counts in the score: how much was sent, and which limits it passed (policy-engine §4).
public struct LargeUpload: Sendable, Codable, Hashable {
    /// How many bytes were sent.
    public let bytes: UInt64

    /// Whether it is more than five times what the actor usually sends to a new destination, where that usual is known.
    ///
    /// Where the table had to leave the usual out, an upload to a new destination counts with this false: the actor is
    /// taken to send nothing usually (§8.2), and no sentence may quote that stand-in or compare with it. The same holds
    /// for an actor only taken to be macOS: macOS's usual still sets the limit, and is not said to be this actor's.
    public let isOverKnownUsual: Bool

    /// Whether it is over the size limit, which applies to any destination.
    public let isOverSizeLimit: Bool
}
