// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// What the engine notes of an answer that rests on a program still to be read (`SessionEngine+LateReadings`).
extension SessionEngine {
    /// What an answer rests on that may still be read, and when it was asked for. Moments are counted as the engine
    /// resolves them, since two can have one time.
    ///
    /// The memory can come to keep a session for a process whose answer is that it is in none: a walk up from what it
    /// starts goes past it, and remembers on its way what it finds above. So a process has the moments of its own
    /// walks, that of the walks past it, and the one since which the memory keeps a session for it.
    struct Notes: Sendable {
        /// Whether the signature of the program the process runs is still to be read.
        var isToCome = false
        /// Whether that program was seen to be an agent, when the process was last asked about or before.
        private(set) var isKnownAgent = false
        /// The nearest process above it, by parent links, whose reading may change the answer: its own program is still
        /// to be read, or it rests on another one.
        var restsOn: ProcessKey?
        /// The same from the process responsible for it upwards, which only an answer that the memory does not keep
        /// asks.
        var asks: ProcessKey?
        /// The moment the process was first seen to run the program it runs, or zero if it never ran another. Zero too
        /// for one that came to run it when there were no notes of it: nothing rests on what it ran before. If the
        /// program was read, and only a new registry file made it known as an agent, the moment of that.
        private(set) var programSince = 0
        /// The first moment in which its own walk by parents found no session for it, and the latest: a program above
        /// it may have begun between. There are none if the first walk found one, or it began a session of its own
        /// since.
        private(set) var openSince: Int?
        private(set) var openIn: Int?
        /// The latest moment in which a walk from below went past it and found none.
        private(set) var passedIn: Int?
        /// The moment since which the memory keeps a session for it, or zero if there were no notes of it then:
        /// whatever is still to be read above it began to run later.
        private(set) var rememberedIn: Int?
        /// Whether that is a session of its own, which nothing above it decided.
        private(set) var isInItsOwn = false

        init(rememberedIn: Int? = nil, isKnownAgent: Bool = false) {
            self.rememberedIn = rememberedIn
            self.isKnownAgent = isKnownAgent
        }

        /// Whether they say no more than having none does.
        var saysNothing: Bool {
            !isToCome && restsOn == nil && asks == nil
        }

        /// Up to which moment what is below asks about a program above: a process the memory keeps a session for passes
        /// that on, and so when it came into it. Past any other a walk goes on, unless it is read and noted all the
        /// same: then the way up from there is gone, and what is below has only what this one was last told.
        var passesOn: Int? {
            guard rememberedIn == nil, !isToCome else { return rememberedIn }
            return [openIn, passedIn].compactMap(\.self).max()
        }

        /// When it began the session it turns out to be the root of, with a program it runs since this moment, once it
        /// is found to have been in another than its answer said. It was in a session of the agent it runs, so its own
        /// began as it came into the other one, or as that agent was known if that came later. What came through it
        /// before stays.
        func beganItsOwn(running program: Int) -> Int {
            max(program, rememberedIn ?? 0)
        }

        /// When the session began that its program, read only later, shows it to be the root of: as it began to run the
        /// program, or was first asked about. `nil` if that is not noted.
        var beganWithProgram: Int? {
            (openSince ?? rememberedIn).map { max(programSince, $0) }
        }

        /// Notes the program that the process is seen to run in this moment: whether it is another one than until now,
        /// and whether it is an agent. To be told before `isToCome`, which says whether it was still to be read.
        mutating func runs(anAgent isAgent: Bool, isAnother: Bool, in moment: Int) {
            if isAnother || isAgent && !isKnownAgent && !isToCome {
                programSince = moment
            }
            isKnownAgent = isAgent || isKnownAgent && !isAnother
        }

        /// Notes that its own walk found no session for the process in this moment. So the memory keeps none for it:
        /// one it kept before, it had to let go of.
        mutating func foundNone(in moment: Int) {
            openSince = openSince ?? moment
            openIn = moment
            rememberedIn = nil
            isInItsOwn = false
        }

        /// Notes that its own walk found none where the way up is gone: the table let go of a process between. What the
        /// memory would keep for it then is of the latest moment in which a walk went up from it, its own or one past
        /// it, so that is the moment its answer is of. If the memory had to let go of the session it was in, that one
        /// still says as of when: a session of its own as of when nothing above it counts any more.
        mutating func foundNoneFromHere() {
            guard rememberedIn == nil, let latest = [openIn, passedIn].compactMap(\.self).max() else { return }
            openSince = openSince ?? latest
            openIn = latest
        }

        /// Notes that a walk from below went past it in this moment and found none. A later one may have too: this one
        /// is of an earlier moment if an answer is worked out again.
        mutating func wasPassed(in moment: Int) {
            passedIn = max(passedIn ?? moment, moment)
        }

        /// Notes that the memory keeps a session for the process since this moment, and whether that is its own: then
        /// nothing above it decides where it is any more.
        mutating func cameIntoSession(in moment: Int, isOwn: Bool) {
            if isOwn {
                openSince = nil
                openIn = nil
                passedIn = nil
            }
            rememberedIn = moment
            isInItsOwn = isOwn
        }

        /// Notes that the process was found to have been in another session since a moment: by its answer, or only by
        /// what the memory keeps for it. A walk from before that found none still rests on what is above the program
        /// read.
        mutating func wasCorrected(since moment: Int, isAnswer: Bool) {
            func before(_ asked: Int?) -> Int? {
                asked.flatMap { $0 < moment ? $0 : nil }
            }
            if isAnswer {
                openIn = before(openIn) ?? before(openSince)
                openSince = before(openSince)
            }
            passedIn = before(passedIn)
            rememberedIn = moment
            isInItsOwn = false
        }

        /// Takes on what a process above passed on until now, before that one's notes change or are forgotten: the
        /// moment it came into the session the memory keeps for it, and since when a walk had found none for it before
        /// that.
        ///
        /// A walk that found none never came through a session kept above. If it was asked after that one was there,
        /// the memory had let go of that one, and the walk went on past it: it stays as of when it was asked.
        ///
        /// If the answer names no session (`isInSession`), only a walk from below brought the process into the one the
        /// memory keeps. When the one above was asked is then no moment of that answer, which may be older: it counts
        /// for what the memory keeps alone, as a walk past the process does.
        mutating func takeOver(_ above: Self, isInSession: Bool) {
            guard let moment = above.passesOn else { return }
            let latest = isInSession ? above.passedIn : [above.openIn, above.passedIn].compactMap(\.self).max()
            func capped(_ asked: Int?) -> Int? {
                asked.map { min($0, moment) }
            }
            if above.rememberedIn == nil {
                openSince = capped(openSince)
                openIn = capped(openIn)
                passedIn = capped(passedIn)
            } else if openIn == nil, isInSession {
                openSince = above.openSince
                openIn = above.openIn
            }
            // After an eviction a later walk can find the parent in no session. That walk says nothing about
            // a child already in a session, even if the parent still has earlier moments to pass on.
            if passedIn == nil, let rememberedIn, let latest, latest <= rememberedIn {
                passedIn = latest
            }
            rememberedIn = capped(rememberedIn)
        }
    }

    /// The way down from a program still to be read, or read just now, to an answer that rests on it. It is followed
    /// one process at a time, to tell which of them were in the program's session all along if it shows an agent.
    struct WayDown {
        /// The moment the program began to run.
        let since: Int
        /// The latest moment of which what is below asks about the program.
        private(set) var asOf = Int.max
        /// A session that began below this process stays as it is: the program's, or the nearest one that is itself
        /// found to have been in the program's session. What is in the session of a process above came into it through
        /// that one, and goes with it: also through one between that has begun a session of its own since.
        private(set) var stays: ProcessKey
        /// Whether that one, which had exited, also began one that only walks from below know of (`hasBegunUnseen`).
        /// Then what came into that one stays too.
        var staysInOwn = false
        /// Whether the last one passed leads whoever asks it, as the process responsible, to the program's session: not
        /// if the nearest with a session stays in another one.
        private(set) var leadsUp = true

        init(from read: ProcessKey, since: Int) {
            self.since = since
            stays = read
        }

        /// Whether a session begun by this process stays as it is.
        func stays(begunBy root: ProcessKey) -> Bool {
            SessionEngine.startsFirst(stays, root) || staysInOwn && root == stays
        }

        /// This moment, if what was asked in it, below what is passed, was asked while the program ran.
        func moment(_ asked: Int?) -> Int? {
            asked.flatMap { since <= min($0, asOf) ? $0 : nil }
        }

        /// The first of these moments that the program ran by.
        func first(of asked: Int?...) -> Int? {
            asked.compactMap(moment).min()
        }

        /// Goes on past a process on the way with these notes, which was in the program's session or not, and which the
        /// memory keeps a session for or not.
        mutating func pass(_ key: ProcessKey, _ own: Notes, isInSession: Bool, isKept: Bool) {
            asOf = min(asOf, own.passesOn ?? .max)
            if isInSession {
                stays = key
                staysInOwn = false
            }
            leadsUp = isInSession || leadsUp && !isKept
        }
    }
}
