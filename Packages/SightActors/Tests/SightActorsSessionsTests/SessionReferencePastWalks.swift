// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// The reference's own statement of what a program read late changes (actors-and-agents §4, "A program read after its
/// process started others"): the answers given meanwhile become what they would have been with the program known from
/// the start.
///
/// The model keeps every walk it ever made, whole and in order, and from which walk on the memory kept which session
/// for each process. Once a program is read and shows an agent, it goes through all the walks since the process began
/// to run it once more, each from the top down, and says of every process on them whether it was in the agent's session
/// by then. The engine keeps neither walks nor sessions of the past: it notes two moments and the nearest process above
/// and works from those.
///
/// The two share what they share for every other answer, the table, the resolver and the memory, and two calls on the
/// memory: `remember(_:startedIn:through:reach:)` and `doubtChain(of:)`. Those write one entry each. Which process,
/// which session and since when is decided here, and so is what lies above, by the model's own walk. What the first of
/// them writes of a change's doubt is held to the memory that was never told of one (`ChangeDoubt`).
struct PastWalks {
    /// One walk up from a process that was asked about.
    struct Walk {
        /// The processes it went past, nearest first.
        var keys: [ProcessKey]
        /// Whether the memory had let go of one of them that was in a session.
        var isPastLost: Bool
        var moment: Int
    }

    /// The session the memory kept for a process, or none, from one walk on.
    struct Stay {
        var session: SessionRoot?
        var walk: Int
    }

    /// The program a process ran when it was last asked about.
    struct Program {
        /// How many it had left before it.
        var left: Int
        /// The moment that first showed it.
        var began: Int
        var isStillToRead: Bool
        /// The moment since which it counts as an agent: the first that showed it to be one, or, if it was still to be
        /// read until then, the one it began in.
        var isAgentSince: Int?
    }

    /// What a program read late did, each of which a share of the streams must reach.
    static let cases = [
        "read late, an answer of no session worked out again",
        "read late, an answer of an outer session worked out again",
        "read late, only what the memory keeps corrected",
        "read late, a session that began below lacks the one found",
        "read late, above one that a new file made known, which began a session with that file",
        "read late, above one that had exited before a new file knew its agent",
        "read late, above one that came into the session of such a one",
    ]

    var walks: [Walk] = []
    var moment = 0
    var stays: [ProcessKey: [Stay]] = [:]
    /// The sessions that began with a walk past their roots and not with one from there: each root had exited before a
    /// new file knew its agent, so its own answer names no session of its own. They stay though such a root is found to
    /// have been in another.
    private(set) var begunUnseen: [ProcessKey: Stay] = [:]
    /// The walk each process's own answer came of.
    var asked: [ProcessKey: Int] = [:]
    var programs: [ProcessKey: Program] = [:]
    /// The processes that this moment found to have been in another session than the memory kept for them, and those of
    /// them whose own answers are worked out again for it, with that session.
    var moved: Set<ProcessKey> = []
    var movedTo: [ProcessKey: SessionRoot] = [:]
    /// The moment in which each of them came into the session found.
    var cameIn: [ProcessKey: Int] = [:]
    /// The sessions whose chains this moment found to lack one.
    var doubted: Set<SessionRoot> = []
    /// The moments the document says are noted of a process, as they were when a program read late first moved it.
    var noted: [ProcessKey: [Int]] = [:]

    /// Writes those down: the first and the latest in which the process was asked about, the latest in which a walk
    /// only went past it, each before it was in a session, and the one in which it came into that. What was noted
    /// before it began a session of its own is let go of, but not if only a walk past it knows of that one.
    mutating func noteMoments(of key: ProcessKey) {
        guard noted[key] == nil else { return }
        let known = stays[key] ?? []
        let own = known.last { $0.session?.process == key && $0.walk != begunUnseen[key]?.walk }?.walk ?? -1
        let came = known.last { $0.session != nil && $0.walk > own }?.walk
        let found = walks[(own + 1) ..< (came ?? walks.count)].filter { $0.keys.contains(key) }
        let asked = found.filter { $0.keys.first == key }, passed = found.last { $0.keys.first != key }
        noted[key] = [asked.first, asked.last, passed, came.map { walks[$0] }].compactMap { $0?.moment }
    }

    /// Whether one of those lies between two moments: the one that a process came into a session in, and the one that
    /// another program began in. If not, nothing tells that it was in the session before the other began. True for a
    /// process that no reading moved, since what it was found in is noted as it was.
    func isNoted(_ key: ProcessKey, from first: Int, until other: Int) -> Bool {
        noted[key]?.contains { $0 >= first && $0 < other } ?? true
    }

    /// The session the memory kept for a process at a walk, once the walk was made.
    func stay(of key: ProcessKey, at walk: Int) -> Stay? {
        stays[key]?.last { $0.walk <= walk }
    }

    /// The walk from which on a session was its root's own.
    func start(of session: SessionRoot) -> Int {
        stays[session.process]?.first { $0.session == session }?.walk ?? 0
    }

    /// Notes what the memory keeps for a process now, if that is news.
    mutating func note(_ session: SessionRoot?, for key: ProcessKey) {
        guard stays[key]?.last?.session != session else { return }
        let stay = Stay(session: session, walk: walks.count - 1)
        stays[key, default: []].append(stay)
        if session?.process == key, begunUnseen[key] == nil, asked[key].map({ $0 < stay.walk }) ?? false {
            begunUnseen[key] = stay
        }
    }

    /// The sessions these processes began unseen are one with another now, so there are none that stay.
    mutating func forgetBegunUnseen(by processes: Set<ProcessKey>) {
        for key in processes {
            begunUnseen[key] = nil
        }
    }

    /// Writes down that a process was in a session from a walk on, until the one by which it began one of its own.
    mutating func rewrite(_ key: ProcessKey, in session: SessionRoot, from walk: Int, until own: Int = .max) {
        let known = stays[key] ?? []
        stays[key] = known.filter { $0.walk < walk } + [Stay(session: session, walk: walk)]
            + known.filter { $0.walk >= own }
    }

    /// The table let go of a process: nothing is worked out for it again. Where it was at the walks past it still
    /// counts for what was asked about below it.
    mutating func forget(_ key: ProcessKey) {
        asked[key] = nil
        programs[key] = nil
    }
}
