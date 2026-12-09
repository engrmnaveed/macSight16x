// SPDX-License-Identifier: Apache-2.0

/// What erasing vitals history achieved.
public enum EraseResult: Sendable, Equatable {
    /// Every vitals row is deleted, the file was rebuilt without them, and the WAL is empty.
    case erased
    /// Every vitals row is deleted and the file was rebuilt, but another connection kept the WAL from being emptied,
    /// so pages that held deleted rows may still be in it until the next checkpoint.
    case oldPagesMayRemain
}
