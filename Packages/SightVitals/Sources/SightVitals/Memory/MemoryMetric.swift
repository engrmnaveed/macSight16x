// SPDX-License-Identifier: Apache-2.0

/// The metrics the memory source reads. How each is worked out is in docs/engineering/vitals/memory.md.
///
/// There is one of each, so none has a `MetricInstance`.
public enum MemoryMetric {
    /// Memory in use, in bytes, as Activity Monitor's "Memory Used": physical memory less free pages and file-backed
    /// pages. Not the sum of app, wired and compressed memory: the notes file says what the difference holds, and
    /// nothing guarantees it is zero or more.
    public static let used: MetricName = "memory.used"

    /// Memory apps hold for themselves, in bytes, as Activity Monitor's "App Memory": anonymous pages less
    /// purgeable ones.
    public static let app: MetricName = "memory.app"

    /// Memory that cannot be compressed or paged out, in bytes, as Activity Monitor's "Wired Memory".
    public static let wired: MetricName = "memory.wired"

    /// Memory that holds compressed pages, in bytes, as Activity Monitor's "Compressed".
    public static let compressed: MetricName = "memory.compressed"

    /// Memory the system can take back at once, in bytes, as Activity Monitor's "Cached Files": file-backed pages
    /// and purgeable pages.
    public static let cached: MetricName = "memory.cached"

    /// Memory that holds nothing, in bytes, as `vm_stat`'s "Pages free": free pages less speculative ones.
    public static let free: MetricName = "memory.free"

    /// The share of physical memory in use: `used` over the machine's physical memory, a fraction from 0 to 1.
    public static let usedShare: MetricName = "memory.used.share"

    /// Swap in use, in bytes, as Activity Monitor's "Swap Used".
    public static let swapUsed: MetricName = "memory.swap.used"

    /// Swap space set up now, in bytes. The system adds and removes swap files as it needs them, so this changes, and
    /// is 0 while there is none.
    public static let swapTotal: MetricName = "memory.swap.total"

    /// Memory pressure, a state: the raw value of a `MemoryPressure` (0 normal, 1 warning, 2 critical). Unknown
    /// until the level first changes after the source is made.
    public static let pressure: MetricName = "memory.pressure"

    /// Every metric the memory source reads.
    public static let all: [MetricName] = [
        used, app, wired, compressed, cached, free, usedShare, swapUsed, swapTotal, pressure,
    ]
}
