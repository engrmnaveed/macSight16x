// SPDX-License-Identifier: Apache-2.0

/// The processes a run looked at, in tree order: a parent before everything below it.
public struct Listing: Sendable, Equatable {
    /// The processes, numbered from 1.
    public let processes: [ListedProcess]
    /// False when a limit stopped the listing before it reached every process it was after.
    public let isComplete: Bool
    /// How many of the processes the person named could not be found.
    public let pointedAtNotFound: Int
}
