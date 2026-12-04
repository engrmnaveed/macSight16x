// SPDX-License-Identifier: Apache-2.0

/// Whose processes a per-process reader can measure.
///
/// The same two cases as `ProcessScope` in `SightNet`, which this package may not import
/// (docs/engineering/architecture.md §3). The raw values match, so the two can become one type in `SightCore`.
public enum ProcessUsageScope: String, Sendable, Codable, Hashable, CaseIterable {
    /// Only processes of the logged-in account. The system's and other accounts' processes are counted, not measured.
    case sameUser
    /// Every process on the Mac.
    case allProcesses
}
