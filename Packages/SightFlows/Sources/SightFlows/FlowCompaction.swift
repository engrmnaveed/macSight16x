// SPDX-License-Identifier: Apache-2.0

/// Whether the store's files may still hold a copy of a far end that its tables no longer have.
///
/// A database keeps old copies in space it does not use. The store rebuilds its files without them, which is called a
/// compaction, and says here how that stands.
public enum FlowCompaction: Sendable, Hashable {
    /// Nothing was cleared since the files were last rebuilt, as far as the store knows. It does not know of a far end
    /// cleared before a crash.
    case notOwed

    /// The files were rebuilt, and hold nothing that was cleared.
    case done

    /// A far end was cleared, and the files are rebuilt within the store's interval.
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
