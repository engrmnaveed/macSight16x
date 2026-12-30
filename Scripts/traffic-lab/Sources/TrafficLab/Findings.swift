// SPDX-License-Identifier: Apache-2.0

/// What the lab found, in counts and times alone. Every count has one meaning; `LabRules` says which break a rule.
struct Findings: Sendable, Equatable {
    /// What became of the lasting connections of one length of life.
    struct Life: Sendable, Equatable {
        var made = 0
        var missed = 0
        /// The sum of each one's chance of being missed, by its own length and the time between two looks.
        var expected = 0.0

        /// The share missed, in per cent.
        var share: Double {
            made == 0 ? 0 : Double(missed) / Double(made) * 100
        }

        /// The share that spike S7's rule gives: max(0, 1 − L/T).
        var rule: Double {
            made == 0 ? 0 : expected / Double(made) * 100
        }
    }

    /// One kind of connection that `curl` makes.
    struct ChildKind: Sendable, Hashable {
        let hold: Int
        let atOnce: Int
        /// Whether the fork watch looks at the shell that starts it.
        let isWatched: Bool
    }

    /// What became of the connections of one kind.
    struct Children: Sendable, Equatable {
        var made = 0
        var seen = 0

        /// The share seen, in per cent.
        var share: Double {
            made == 0 ? 0 : Double(seen) / Double(made) * 100
        }
    }

    // MARK: Whose they are

    /// The connections made that were compared.
    var made = 0
    /// Of those, the ones that were reported.
    var seen = 0
    /// Reported where they belong: under the session of their owner, or under none where the owner is in none.
    var right = 0
    /// Reported under a session that is not their owner's.
    var wrong: [LabOwner: Int] = [:]
    /// Reported under no session, though their owner is in one.
    var underNone: [LabOwner: Int] = [:]
    /// The server's own ends that were reported, those of them that were put under a session, and those that were open
    /// across a whole look and not reported.
    var serverEnds = 0
    var serverEndsUnderASession = 0
    var serverEndsUnseen = 0
    /// Answers that could still have changed when they were compared.
    var provisional = 0

    // MARK: What a look could see

    /// The connections that were open across a whole look.
    var openAcrossALook = 0
    /// Of those, the ones that were not reported, and the ones reported under no session though their owner is in one.
    var openAcrossALookUnseen = 0
    var openAcrossALookUnderNone = 0
    /// The connections that lived so long that a look always sees them, and those of them that were neither seen nor
    /// inside a gap.
    var long = 0
    var longUnseenOutsideGaps = 0

    // MARK: What is missed

    /// The lasting connections by how long they were held, in milliseconds.
    var lives: [Int: Life] = [:]
    /// Lasting connections that were open in a gap, which are not among those.
    var livesInAGap = 0
    var children: [ChildKind: Children] = [:]

    // MARK: Looks and gaps

    var looks = 0
    /// The spans in which no look came for more than two intervals, and those of them that no gap tells of.
    var spansWithoutALook = 0
    var spansWithoutAGap = 0
    var gaps = 0

    // MARK: What should not be

    /// Reported connections that none of those made matches, or that matches one already matched.
    var unmatched = 0
    /// Reported connections that had not ended long after they were closed.
    var neverEnded = 0
    /// Changes the store would have refused.
    var refused = 0
    /// The browser's connections, those of them that were reported, and the records that say where one went.
    var browserMade = 0
    var browserSeen = 0
    var browserFarEnds = 0
    /// Connections of others than the browser whose far end was not kept.
    var farEndsLost = 0

    /// The records of the wrong session, of every owner.
    var wrongInAll: Int {
        wrong.values.reduce(0, +) + serverEndsUnderASession
    }

    var underNoneInAll: Int {
        underNone.values.reduce(0, +)
    }
}
