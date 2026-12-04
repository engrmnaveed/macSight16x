// SPDX-License-Identifier: Apache-2.0

/// How many processes one pass listed, and what became of each.
///
/// Every listed process is counted exactly once: it was read, it could not be read, or it ended between the listing
/// and the read. A process that could not be read has no figures at all, never zeros, and is not named.
public struct ProcessCoverage: Sendable, Codable, Hashable {
    /// Processes whose figures were read.
    public let read: Int
    /// Processes the system would not let this reader measure, such as those of root and the system's own accounts.
    public let notReadable: Int
    /// Processes that ended between the listing and the read.
    public let exited: Int

    /// Makes a count of one pass.
    public init(read: Int, notReadable: Int, exited: Int) {
        self.read = read
        self.notReadable = notReadable
        self.exited = exited
    }

    /// Every process in the system's list when the pass began.
    public var listed: Int {
        read + notReadable + exited
    }
}
