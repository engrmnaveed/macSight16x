// SPDX-License-Identifier: Apache-2.0

/// What the pipeline hands the store in one commit: written in one transaction, all or nothing.
public struct FlowBatch: Sendable, Hashable {
    /// How far each run touched has got.
    public let runs: [FlowRunProgress]

    /// The sessions found or changed, each with its latest facts. Written before the connections that name them.
    public let sessions: [FlowSession]

    /// The connections' changes, in the order the pipeline met them, which is the order of their revisions.
    public let changes: [FlowChange]

    /// The exits of processes. Written after the connections that name them.
    public let exits: [FlowProcessExit]

    /// The gaps met.
    public let gaps: [FlowGap]

    /// The minutes of coverage closed.
    public let coverage: [CoverageReading]

    /// Makes a batch.
    public init(
        runs: [FlowRunProgress] = [],
        sessions: [FlowSession] = [],
        changes: [FlowChange] = [],
        exits: [FlowProcessExit] = [],
        gaps: [FlowGap] = [],
        coverage: [CoverageReading] = []
    ) {
        self.runs = runs
        self.sessions = sessions
        self.changes = changes
        self.exits = exits
        self.gaps = gaps
        self.coverage = coverage
    }

    /// Whether it holds nothing to write.
    public var isEmpty: Bool {
        runs.isEmpty && sessions.isEmpty && changes.isEmpty && exits.isEmpty && gaps.isEmpty && coverage.isEmpty
    }
}

extension FlowBatch: RedactedPrinting {
    /// A fixed placeholder. Nothing observed is printed.
    public static let placeholder = "<flow batch>"
}
