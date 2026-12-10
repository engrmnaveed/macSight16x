// SPDX-License-Identifier: Apache-2.0

/// One process in a listing, as read. It carries no process id: an index and its parent's index say where it
/// sits, and mean nothing beyond the run.
public struct ListedProcess: Sendable, Equatable {
    /// Its place in the listing, counting from 1.
    public let index: Int
    /// The index of its parent, or `nil` when the parent is not in the listing.
    public let parentIndex: Int?
    /// Why it is in the listing.
    public let role: ProcessRole
    /// The executable path, untrusted.
    public let path: Observation<String>
    /// The code signature facts, untrusted text inside.
    public let signing: Observation<SigningFacts>
    /// Set when the system would not say which processes are below this one.
    public let descendantsNotRead: ReadFailure?
}
