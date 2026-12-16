// SPDX-License-Identifier: Apache-2.0

/// What the session seam can say about one process (`SessionSource.attribution(of:)`): the resolver's latest answer, or
/// why there is none. It never guesses.
public enum SessionAttribution: Sendable, Hashable {
    /// The resolver's latest answer, with whether an answer of no session is in doubt.
    case answered(ProcessAnswer)

    /// The process stream has reported the process, and its answer is not worked out yet for what the stream last said
    /// of it: news of it waits for its moment to end (a change of registry file restates every running process so), or
    /// a run of the stream (the opening, a resync, a second opening) is under way. An answer given before is not
    /// given meanwhile: it may no longer hold.
    case notYetResolved

    /// The engine holds no record of the process: the stream has not reported it yet, or it exited and its record was
    /// let go of. The two cannot be told apart, and neither is an answer.
    case notYetSeen
}
