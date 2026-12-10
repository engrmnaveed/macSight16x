// SPDX-License-Identifier: Apache-2.0

/// The most a pcapng reader keeps in memory and the most a writer writes, whatever a file says.
///
/// A capture file may be hostile (security-privacy §5), so every length in it is checked against what is left of the
/// file and against these before anything is allocated or read. Text read from a file is kept as its bytes, which
/// count against the block; the text shown is made from at most `PcapngText.shownLimit` of them, when asked for.
public enum PcapngLimits {
    /// The largest block that is read or written whole, in bytes: 1 MiB.
    ///
    /// Four times 256 KiB, the largest snapshot length capture tools commonly use, which leaves room for a packet's
    /// options. A block the reader skips is passed over by its length without being read, and may be larger.
    public static let blockBytes = 1_048_576

    /// The most options one block may carry, not counting the end-of-options marker.
    ///
    /// Most options may appear once in a block. The repeatable ones (comments, hashes, verdicts, custom options and
    /// process and thread pairs) number a few in practice. The cap bounds how many values one block expands into.
    public static let optionsPerBlock = 512

    /// The most interfaces one section may describe.
    ///
    /// A capture describes one interface for each network interface it saw, a few dozen on a Mac. The reader keeps
    /// 16 bytes for each interface of the section it is reading, so the table stays under 64 KiB.
    public static let interfacesPerSection = 4096

    /// How much of a file the reader asks the system for at a time, in bytes: 256 KiB.
    ///
    /// Large enough that reading a file costs few system calls, small next to `blockBytes`.
    public static let readAheadBytes = 262_144

    /// The most memory a reader holds while it reads one block, in bytes: 4 MiB.
    ///
    /// The read-ahead buffer (256 KiB), one block of at most `blockBytes`, the value made from it, and the interface
    /// table (64 KiB) come to about 2.4 MiB. The value keeps the block's bytes, text included, so it is no larger than
    /// the block plus the bookkeeping for at most `optionsPerBlock` options. The rest is headroom for the allocator.
    /// The cost tests in the package's tests measure it, on hostile files as well as ordinary ones.
    public static let readerMemoryBytes = 4_194_304
}
