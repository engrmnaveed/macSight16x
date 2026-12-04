// SPDX-License-Identifier: Apache-2.0

/// What one read of the CPU returned: every core's counters and the load averages, as plain values.
///
/// The CPU source keeps the previous snapshot and turns the pair into readings with `CPUUsage`.
struct CPUSnapshot: Sendable, Codable, Hashable {
    /// Each core's counters, in the order the system lists its processors. A core's position is its index.
    var cores: [CPUTicks]
    /// The load averages, read at the same time.
    var loadAverages: LoadAverages
}
