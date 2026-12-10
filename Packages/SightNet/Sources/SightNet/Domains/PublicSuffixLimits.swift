// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The most a public suffix list may hold. A list past any limit is refused whole (destinations.md §1.4).
///
/// Each limit is checked before the memory it bounds is taken. The bundled copy is well inside every one.
public enum PublicSuffixLimits {
    /// The largest file, in bytes: 1 MiB. A caller reading the file checks its size on disk against this before
    /// reading it; the reader checks it again before anything else.
    public static let fileBytes = 1_048_576

    /// The most lines a file may have, counting a last line with no line feed.
    public static let lines = 65536

    /// The longest line, in bytes, not counting its line feed.
    public static let lineBytes = 1024

    /// The most rules a file may have.
    public static let rules = 32768

    /// The longest label of a rule once encoded, in bytes, `xn--` included. The same limit as for a host name.
    public static let labelBytes = HostName.maximumLabelBytes

    /// The longest rule once encoded, in bytes, without its `!`. The same limit as for a host name.
    public static let ruleBytes = HostName.maximumBytes
}
