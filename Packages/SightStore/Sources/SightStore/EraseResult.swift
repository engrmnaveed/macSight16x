// SPDX-License-Identifier: Apache-2.0

/// What erasing vitals history achieved.
public enum EraseResult: Sendable, Equatable {
    /// Every vitals row is deleted, the file was rebuilt without them, and the WAL is empty.
    case erased
    /// Every vitals row is deleted, but the files are not cleaned: there was too little room to rebuild them, another
    /// connection kept the WAL from being emptied, or a quit gave the rebuild up. Pages that held deleted rows may
    /// still be in them. That stays owed, and is done when the database is next opened at the latest.
    case oldPagesMayRemain
}
