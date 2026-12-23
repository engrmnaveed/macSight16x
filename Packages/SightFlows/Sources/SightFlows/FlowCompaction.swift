// SPDX-License-Identifier: Apache-2.0

/// Whether the store's files may still hold a copy of something that its tables no longer have.
///
/// A database keeps old copies in space it does not use. The store rebuilds its files without them, which is called a
/// compaction, and says here how that stands.
public enum FlowCompaction: Sendable, Hashable {
    /// Nothing asked for one since the files were last rebuilt.
    case notOwed

    /// The files were rebuilt, and hold nothing that was deleted before.
    case done

    /// The files are rebuilt within the store's interval while Sight runs. After a quit, one that something cleared
    /// asked for runs at the next start, and one for old rows alone some minutes after it.
    case owed

    /// The files could not be rebuilt. It is still owed, and is tried again after the store's interval.
    case failed(FlowCompactionFailure)
}

/// Why the store's files could not be rebuilt.
public enum FlowCompactionFailure: Sendable, Hashable, CaseIterable {
    /// The disk has no room for the copy it is made from.
    case noRoom

    /// The database was in use past the store's limit, as while another process reads it.
    case busy

    /// The store is not open, or was closed.
    case notOpen

    /// Anything else the database reported.
    case other
}
