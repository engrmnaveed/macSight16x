// SPDX-License-Identifier: Apache-2.0

/// Everything one run prints, before it is turned into text or JSON.
public struct Report: Sendable, Equatable {
    /// The processes, in tree order.
    public let processes: [ProcessReport]
    /// False when a limit kept some processes out of the report.
    public let isComplete: Bool
    /// Whether the chain above each process was asked for.
    public let includesAncestors: Bool

    /// Makes the report of a listing, with the home folder shown as `~`.
    public init(_ listing: Listing, home: HomeFolder, includesAncestors: Bool) {
        processes = listing.processes.map { ProcessReport($0, home: home) }
        isComplete = listing.isComplete
        self.includesAncestors = includesAncestors
    }
}
