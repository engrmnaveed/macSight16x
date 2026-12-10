// SPDX-License-Identifier: Apache-2.0

import SightActorsCore

/// The newest file of each kind the app has used, bundled or refreshed, kept for each kind apart. The chooser never
/// uses a refreshed copy older than it, nor another file with its sequence (no rollback).
///
/// The chooser takes it and gives it back, changed only for the kind it chose. Where it is kept between launches is
/// M6's question.
public struct AcceptedDataFiles: Sendable, Hashable {
    /// The newest file used of each kind: its sequence and the digest of its bytes.
    public private(set) var newest: [DataFileKind: RegistryIdentity]

    /// Starts from the newest files used before, or from none.
    public init(newest: [DataFileKind: RegistryIdentity] = [:]) {
        self.newest = newest
    }

    /// The newest file of a kind used, or `nil` if none has been.
    public subscript(kind: DataFileKind) -> RegistryIdentity? {
        newest[kind]
    }

    /// Records that a file of a kind is in use. It becomes the newest only if its sequence is higher: a file with the
    /// newest one's sequence leaves the newest as it was.
    mutating func use(_ identity: RegistryIdentity, of kind: DataFileKind) {
        if identity.sequence > newest[kind]?.sequence ?? 0 {
            newest[kind] = identity
        }
    }
}
