// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Why the store could not do what it was asked. The database file is never deleted or replaced because of one.
public enum StoreError: Error, Sendable, Equatable {
    /// The file could not be created or opened: a missing folder that cannot be made, or no permission.
    case cannotOpen
    /// The file is not a database, or failed SQLite's integrity check, or how far the store got cannot be read from it.
    /// It was left as it was.
    case failedIntegrityCheck
    /// The database was written by a newer version of the app, with changes this version does not know. It was left
    /// as it was.
    case newerSchema
    /// A write did not complete. Nothing of it was kept.
    case writeFailed
    /// The store has been closed.
    case closed
}

/// Each case is one of the store's own fixed words, with nothing observed in it, so the app can log which failure it
/// was in the clear (`SightLog`).
extension StoreError: PubliclyLoggable {}
