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
    /// options. A block whose options have no end-of-options marker is measured as if they had one, as the writer will
    /// add it. A block the reader skips is passed over by its length without being read, and may be larger.
    public static let blockBytes = 1_048_576

    /// The most options one block may carry, not counting the end-of-options marker.
    ///
    /// Most options may appear once in a block. The repeatable ones (comments, hashes, verdicts, custom options and
    /// process and thread pairs) number a few in practice. The cap bounds how many values one block expands into.
    public static let optionsPerBlock = 512

    /// The most interfaces one section may describe.
    ///
    /// A capture describes one interface for each network interface it saw, a few dozen on a Mac. The reader keeps
    /// 16 bytes for each interface of the section it is reading, in a table of 64 KiB it reserves whole.
    public static let interfacesPerSection = 4096

    /// How much of a file the reader asks the system for at a time, in bytes: 256 KiB.
    ///
    /// Large enough that reading a file costs few system calls, small next to `blockBytes`.
    public static let readAheadBytes = 262_144

    /// The most the allocator adds to one buffer when it rounds it up to whole pages, in bytes: 16 KiB, the page size
    /// on Apple silicon.
    public static let allocationRounding = 16384

    /// The most the reader's own buffers take, by construction, in bytes: 1,425,408 (1.36 MiB).
    ///
    /// The read-ahead buffer (`readAheadBytes`), the buffer that holds one block read whole (at most `blockBytes`),
    /// and the interface table (`interfacesPerSection` entries of 16 bytes, reserved whole), each rounded up by at
    /// most `allocationRounding`. Each block the reader returns keeps no more of the file than the block's own
    /// length, at most `blockBytes`, plus the bookkeeping for its options. A test adds these up on the worst files.
    public static let readerBufferBytes = readAheadBytes + blockBytes + interfaceTableBytes + 3 * allocationRounding

    /// The interface table the reader reserves whole: `interfacesPerSection` entries of 16 bytes, 64 KiB.
    public static let interfaceTableBytes = interfacesPerSection * 16

    /// The most memory a reader was measured to need, with margin, in bytes: 8 MiB.
    ///
    /// On the worst files, the process's peak footprint while reading a file once, in a process of its own, was
    /// about 4.5 MiB (the highest seen in any run was 4,751,384 bytes). Over a thousand reads in one process it
    /// rose to about 7.8 MB above its start and then fell again. Both are above `readerBufferBytes` because the
    /// allocator keeps memory a reader has given back for a while before it reuses or returns it. The cost tests
    /// measure it; nothing in the reader enforces it.
    public static let readerMemoryBytes = 8_388_608
}
