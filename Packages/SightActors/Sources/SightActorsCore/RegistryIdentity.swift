// SPDX-License-Identifier: Apache-2.0

/// Which registry file is in use: its sequence, and the SHA-256 digest of its exact bytes.
///
/// Two registries are the same file exactly when these are equal. When the identity in use changes, the owner of
/// the attribution memory tells it, and it keeps what it holds (actors-and-agents §2, Memory).
public struct RegistryIdentity: Sendable, Hashable {
    /// The file's sequence, raised with every signed release.
    public let sequence: Int

    /// The SHA-256 digest of the file's bytes.
    public let digest: RegistryDigest

    /// Makes an identity from a file's sequence and digest.
    public init(sequence: Int, digest: RegistryDigest) {
        self.sequence = sequence
        self.digest = digest
    }
}
