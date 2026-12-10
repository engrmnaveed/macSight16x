// SPDX-License-Identifier: Apache-2.0

/// Memory pressure as the dropdown shows it: a level in words, or the state that stands in its place.
///
/// The system reports pressure only when it changes (docs/engineering/vitals/memory.md §3.3), so until its first
/// change since the app started it is not read yet, which is not a failed read.
public enum MemoryPressureState: Sendable, Codable, Hashable {
    /// No change of level has been reported since the app started.
    case notReadYet
    /// The source cannot report pressure, and why if it says.
    case unavailable(VitalUnavailableReason?)
    /// The last read gave nothing.
    case noReading
    /// The system's normal level.
    case normal
    /// The system's warning level, in words that are not an alarm (copy guide §1).
    case elevated
    /// The system's critical level.
    case high
}
