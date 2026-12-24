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
        /// They are a listed browser's, or of a session that is one's.
        public internal(set) var browser = 0

        /// Whether they are a browser's was still open after the longest wait.
        public internal(set) var timeLimit = 0

        /// It was still open when the room for connections that wait was needed for a newer one.
        public internal(set) var roomLimit = 0

        /// It was still open when Sight quit.
        public internal(set) var quitting = 0

        /// The provider named no process, so nothing could ever settle it.
        public internal(set) var noProcess = 0

        /// They are of an agent's or a bot's session, and no answer in time knew the program the session was
        /// recognized by. Counted apart from the other reasons, whatever ended the wait: an honest agent loses here
        /// where it went for as long as its session goes on.
        public internal(set) var rootNotKnown = 0

        /// They are in no session, and every answer in time said that it may have lost one. Counted apart like the one
        /// before: an ordinary program loses here where it went for as long as the session seam is in doubt about it.
        public internal(set) var sessionMayBeLost = 0

        /// All of them that are not known to be a listed browser's: what was lost.
        public var lost: Int {
            timeLimit + roomLimit + quitting + noProcess + rootNotKnown + sessionMayBeLost
        }
    }

    /// The connections first taken for no browser's and later found to be, or perhaps to be, one's.
    public struct FarEndsTakenBack: Sendable, Hashable {
        /// Their first record still waited to be written, so the store never had where they go.
        public internal(set) var beforeStored = 0

        /// The store had it, and is told to clear it. Each makes the store owe a compaction.
        public internal(set) var afterStored = 0
    }

    /// The connections whose far end stays stored though no signature showed that their program is no browser's, by why
    /// none will be waited for any longer. One may be a browser's, and stays until the store clears it by its program
    /// (store.md §15.9). Those of a crash are not counted: nothing is left to count them.
    public struct FarEndsUnsettled: Sendable, Hashable {
        /// No signature will come: the process was gone before it was read, or the provider cannot read it.
        public internal(set) var unsigned = 0

        /// They had been over for as long as an answer is waited for.
        public internal(set) var timeLimit = 0

        /// The room for those that are over was needed for a newer one.
        public internal(set) var roomLimit = 0

        /// Sight quit.
        public internal(set) var quitting = 0
    }

    /// The connections handed over with their far end, those taken back later included.
    public internal(set) var farEndsKept = FarEndsKept()

    /// The connections handed over with their far end not kept.
    public internal(set) var farEndsNotKept = FarEndsNotKept()

    /// Provisional answers replaced by another.
    public internal(set) var revisions = 0

    /// Of the far ends kept, those a later answer took back.
    public internal(set) var farEndsTakenBack = FarEndsTakenBack()

    /// Of the far ends kept, those no later answer settled.
    public internal(set) var farEndsUnsettled = FarEndsUnsettled()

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
