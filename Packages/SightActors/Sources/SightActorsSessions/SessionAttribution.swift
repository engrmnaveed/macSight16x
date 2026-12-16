// SPDX-License-Identifier: Apache-2.0

/// What the session seam can say about one process (`SessionSource.attribution(of:)`): the resolver's latest answer, or
/// why there is none. It never guesses.
public enum SessionAttribution: Sendable, Hashable {
    /// The resolver's latest answer, with whether an answer of no session is in doubt.
    case answered(ProcessAnswer)

    /// The process stream has reported the process, and its answer is not worked out yet: its moment, or a run of the
    /// stream (the opening or a resync), is still under way.
    case notYetResolved

    /// The engine holds no record of the process: the stream has not reported it yet, or it exited and its record was
    /// let go of. The two cannot be told apart, and neither is an answer.
    case notYetSeen
}
