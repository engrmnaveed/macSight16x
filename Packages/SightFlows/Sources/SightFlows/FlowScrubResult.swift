// SPDX-License-Identifier: Apache-2.0

/// What clearing where the browsers connected achieved.
public struct FlowScrubResult: Sendable, Hashable {
    /// How many stored connections of theirs were cleared.
    public let connections: Int

    /// How the store's files stand after it: `done` when something was cleared and the files were rebuilt without it,
    /// `notOwed` when there was nothing to clear. Whatever it says, every table is clear.
    public let compaction: FlowCompaction

    /// Makes a result.
    public init(connections: Int, compaction: FlowCompaction) {
        self.connections = connections
        self.compaction = compaction
    }
}
