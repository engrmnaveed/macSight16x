// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The bounds every filter is held to, each checked before the work it bounds (filter-language.md §6).
public enum FilterLimits {
    /// The most UTF-8 bytes of filter text. It is checked before anything else is read. Text within it whose written
    /// form would be over it is refused too, so every filter prints as text that reads back.
    public static let textBytes = 65536

    /// The most terms one filter has.
    public static let terms = 64

    /// The most levels of nesting: each `(` and each `not` is one level.
    public static let depth = 16

    /// The most UTF-8 bytes of one value, counted after its escapes are read: as much text as Sight keeps of any
    /// observed name.
    public static let valueBytes = ObservedString.byteLimit

    /// The most `*` one value has.
    public static let stars = 16
}
