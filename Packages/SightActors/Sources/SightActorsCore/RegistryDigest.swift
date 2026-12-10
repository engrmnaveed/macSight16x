// SPDX-License-Identifier: Apache-2.0

/// A SHA-256 digest: 32 bytes. `SightActorsCore` does not compute it; the code that reads the file does, from the
/// same bytes it decodes.
public struct RegistryDigest: Sendable, Hashable {
    /// The number of bytes in a SHA-256 digest.
    public static let byteCount = 32

    /// The digest's bytes.
    public let bytes: [UInt8]

    /// Wraps a digest, or `nil` unless it is exactly `byteCount` bytes.
    public init?(bytes: some Collection<UInt8>) {
        guard bytes.count == Self.byteCount else { return nil }
        self.bytes = Array(bytes)
    }
}
