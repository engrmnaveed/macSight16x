// SPDX-License-Identifier: Apache-2.0

/// Which looks read every process whole, and which compare each with its last whole read (architecture §16.9).
///
/// A whole scan reads every process's key, path and folder, and costs about 1% of a core at one look a second, the
/// whole of NFR-1's budget; a comparison reads one cheap record a process and reads whole only what is new or changed.
/// So a look reads whole when there is nothing to compare with, when its slot is on the background grid (every five
/// seconds from the provider's start: at the background interval, every look), or when its slot is more than the
/// background interval after the last whole scan's, as when a late look skipped the grid's slot. Between whole scans,
/// what a comparison cannot see waits for the next one (`ProcessRead.compare(_:with:)` states it).
public struct WholeScanRule: Sendable, Equatable {
    /// The grid whole scans fall on: the background interval.
    public static let grid = LookScheduler.backgroundInterval

    /// The slot of the last whole scan that read a list, or `nil` before the first.
    public private(set) var lastWholeSlot: Duration?

    /// Makes the rule for a provider that has not scanned yet.
    public init() {}

    /// Whether the look at `slot` reads every process whole.
    public func isWhole(slot: Duration, hasBaseline: Bool) -> Bool {
        guard hasBaseline, let lastWholeSlot else { return true }
        return slot.nanoseconds % max(1, Self.grid.nanoseconds) == 0 || slot - lastWholeSlot > Self.grid
    }

    /// Notes that the look at `slot` read every process whole.
    public mutating func noteWholeScan(at slot: Duration) {
        lastWholeSlot = slot
    }
}
