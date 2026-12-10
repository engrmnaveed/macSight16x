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

    /// 32 zero bytes. The matcher that recognizes nothing carries it, since it comes from no file's bytes
    /// (`AgentMatcher.empty`).
    static let noFile = RegistryDigest(repeating: 0)

    private init(repeating byte: UInt8) {
        bytes = Array(repeating: byte, count: Self.byteCount)
    }
}
