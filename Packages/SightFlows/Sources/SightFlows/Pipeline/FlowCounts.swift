// SPDX-License-Identifier: Apache-2.0

/// What the pipeline did, as numbers only, since it started: never whose connection or where it went. They are for the
/// status, the tests and the log.
public struct FlowCounts: Sendable, Hashable {
    /// The connections written with their far end, by what ruled a browser out.
    public struct FarEndsKept: Sendable, Hashable {
        /// They are an agent's or a bot's activity.
        public internal(set) var inSession = 0

        /// The program's verified signature is no listed browser's.
        public internal(set) var bySignature = 0

        /// Only where the program is, its signature missing or not verified. The weaker evidence: a listed browser's
        /// copy under another name would be among these (store.md §15.8).
        public internal(set) var byPath = 0
    }

    /// The connections written with their far end not kept, by why.
    public struct FarEndsNotKept: Sendable, Hashable {
        /// They are a listed browser's.
        public internal(set) var browser = 0

        /// Whether they are a browser's was still open after the longest wait.
        public internal(set) var timeLimit = 0

        /// It was still open when the room for connections that wait was needed for a newer one.
        public internal(set) var roomLimit = 0

        /// It was still open when Sight quit.
        public internal(set) var quitting = 0

        /// The provider named no process, so nothing could ever settle it.
        public internal(set) var noProcess = 0

        /// All of them that are no listed browser's: what was lost.
        public var lost: Int {
            timeLimit + roomLimit + quitting + noProcess
        }
    }

    /// The connections written with their far end.
    public internal(set) var farEndsKept = FarEndsKept()

    /// The connections written with their far end not kept.
    public internal(set) var farEndsNotKept = FarEndsNotKept()

    /// Provisional answers replaced by the final one.
    public internal(set) var revisions = 0

    /// Of those, how many were found to be, or perhaps to be, a browser's after their far end was written. Each makes
    /// the store owe a compaction.
    public internal(set) var farEndsTakenBack = 0

    /// Records left out because they broke the stream's contract or hold a value the store cannot.
    public internal(set) var recordsRefused = 0

    /// Later records whose far end differed from the first one's, which is the one kept.
    public internal(set) var farEndsChanged = 0

    /// Changes left out because the store refused them. Each is a fault in Sight.
    public internal(set) var changesRefused = 0

    /// Writes that failed and were tried again.
    public internal(set) var writesFailed = 0

    /// Times a provider's stream was not read because there was no room for more.
    public internal(set) var pauses = 0
}
