// SPDX-License-Identifier: Apache-2.0

/// Where the vitals views read per-process figures from.
///
/// `ProcessSampler` provides them from this Mac. Demo mode can provide fixed snapshots. Per-process figures are not
/// metrics (docs/decisions.md #28): they keep no history, only the newest snapshot.
public protocol ProcessUsageProvider: Sendable {
    /// The newest snapshot, or `nil` before the first pass.
    func latest() async -> ProcessSnapshot?

    /// A new stream that starts with the newest snapshot, if there is one, then gives each new one. A subscriber that
    /// falls behind gets only the newest.
    func updates() async -> AsyncStream<ProcessSnapshot>

    /// Says whether someone is looking at a list of processes, so the list is read more often.
    func setWatched(_ isWatched: Bool) async
}
