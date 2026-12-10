// SPDX-License-Identifier: Apache-2.0

/// Which data file a decision table was compiled with: the file's sequence and the first 8 bytes of its digest. The
/// table's header carries one for the knowledge base and one for the agent registry, so the filter and the app can
/// tell which files a table was compiled with (policy-engine §8.1).
public struct DataIdentity: Sendable, Hashable {
    /// The file's sequence.
    public let sequence: UInt64

    /// The first 8 bytes of its digest.
    public let digestPrefix: [UInt8]

    /// The identity of a file from its sequence and its digest, or `nil` if the digest has fewer than 8 bytes. Only
    /// the first 8 are kept.
    public init?(sequence: UInt64, digest: some Collection<UInt8>) {
        guard digest.count >= 8 else { return nil }
        self.sequence = sequence
        digestPrefix = Array(digest.prefix(8))
    }

    private init(none _: Void) {
        sequence = 0
        digestPrefix = [UInt8](repeating: 0, count: 8)
    }

    /// No file: sequence 0 and a digest of zeros, which no file has.
    public static let none = DataIdentity(none: ())
}
