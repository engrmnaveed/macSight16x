// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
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
    ]

    var walks: [Walk] = []
    var moment = 0
    var stays: [ProcessKey: [Stay]] = [:]
    /// The walk each process's own answer came of.
    var asked: [ProcessKey: Int] = [:]
    var programs: [ProcessKey: Program] = [:]
    /// The processes that this moment found to have been in another session than the memory kept for them, and those of
    /// them whose own answers are worked out again for it, with that session.
    var moved: Set<ProcessKey> = []
    var movedTo: [ProcessKey: SessionRoot] = [:]
    /// The sessions whose chains this moment found to lack one.
    var doubted: Set<SessionRoot> = []
    /// The moments the document says are noted of a process, as they were when a program read late first moved it.
    var noted: [ProcessKey: [Int]] = [:]

    /// Writes those down: the first and the latest in which the process was asked about, the latest in which a walk
    /// only went past it, each before it was in a session, and the one in which it came into that.
    mutating func noteMoments(of key: ProcessKey) {
        guard noted[key] == nil else { return }
        let known = stays[key] ?? []
        let own = known.last { $0.session?.process == key }?.walk ?? -1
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
        stays[key, default: []].append(Stay(session: session, walk: walks.count - 1))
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

extension SessionReferenceModel {
    /// Resolves what the moment reported, oldest start first, and with it what a program read in the moment changes,
    /// each in its turn.
    mutating func takeTurns() {
        past.moment += 1
        weaker.mayChange.formUnion(reported.keys)
        var done: Set<ProcessKey> = []
        while let key = reported.keys.filter({ !done.contains($0) }).min(by: Self.startsFirst) {
            done.insert(key)
            let before = answers[key]?.session
            resolve(key)
            // It never was in the session it is taken out of, and is not counted among those that joined it.
            if past.movedTo[key] != nil, let before, before.process != key, before != answers[key]?.session {
                sessions[before]?.joined -= 1
            }
            correct(after: key)
        }
        for (key, answer) in answers {
            if let session = answer.session, past.doubted.contains(session) {
                answers[key] = answer.chainInDoubt
            }
        }
        past.moved = []
        past.movedTo = [:]
        past.doubted = []
    }

    /// Keeps a walk about to be made, with a parent the table let go of in this very moment, which the memory still
    /// answers for.
    mutating func noteWalk(_ line: Lineage, of key: ProcessKey) {
        var keys = line.keys
        if let top = keys.last, case let .known(parent) = table.process(top)?.parent, released.contains(parent) {
            keys.append(parent)
        }
        // One that the memory dropped since the walk before is still where its own answer says, until it is asked about
        // itself.
        let lost = keys.filter { past.stays[$0]?.last?.session != nil && memory.session(of: $0) == nil }
        for above in lost where above == key || answers[above]?.session == nil {
            past.note(nil, for: above)
        }
        past.asked[key] = past.walks.count
        past.walks.append(PastWalks.Walk(
            keys: keys, isPastLost: memory.evictions > 0 && !lost.isEmpty, moment: past.moment
        ))
    }

    /// Keeps what the memory has made of the latest walk. One dropped by the walk itself, longer than the memory has
    /// room for, is noted at the next walk past it.
    ///
    /// A walk cut short that met nothing the memory kept leaves nothing in it. If it found an agent on its way all the
    /// same, the process is where its answer says.
    mutating func noteStays(_ answer: Attribution) {
        for key in past.walks.last?.keys ?? [] {
            if let session = memory.session(of: key) {
                past.note(session, for: key)
            }
        }
        switch answer.link {
        case .itself, .ancestor:
            if let session = answer.session {
                past.note(session, for: answer.process)
            }
        case .remembered, .responsibleProcess:
            break
        }
    }

    /// After a process had its turn: if its program was read late and shows the agent of the session it is in, what was
    /// asked about below it since it began to run the program is asked about again. So it is if the moment moved the
    /// process and it so began a session of its own, which began no sooner than its program counts as an agent.
    private mutating func correct(after key: ProcessKey) {
        guard let record = table.process(key) else { return }
        let agent = resolver.recognizer.sessionRoot(record)?.agent
        let left = programsLeft(by: key)
        let before = past.programs[key].flatMap { $0.left == left ? $0 : nil }
        var program = before ?? PastWalks.Program(left: left, began: past.moment, isStillToRead: false)
        if agent != nil, program.isAgentSince == nil {
            program.isAgentSince = program.isStillToRead ? program.began : past.moment
        }
        program.isStillToRead = record.exit == nil && record.signing == .unknown(.notReported)
        past.programs[key] = program

        let wasRead = before?.isStillToRead == true && !program.isStillToRead
        if wasRead, agent != nil {
            noteRead(key, since: program.began)
        }
        guard let session = answers[key]?.session else { return }
        if wasRead, agent == session.agent {
            goThroughAgain(under: key, in: session, since: program.began)
        } else if past.moved.contains(key), session.process == key {
            goThroughAgain(under: key, in: session, since: program.isAgentSince ?? program.began)
        }
    }

    /// How many programs a process was seen to leave: something known of one no longer held of the next.
    private func programsLeft(by key: ProcessKey) -> Int {
        let seen = doubt.seen[key] ?? []
        return zip(seen, seen.dropFirst()).count { before, after in
            before.executablePath.isKnown && before.executablePath != after.executablePath
                || before.signing.isKnown && before.signing != after.signing
        }
    }

    /// Goes through every walk since `began` again, now that `top` is known to have been in `session` all along.
    ///
    /// From the top of a walk down: a process that was in a session by then keeps it, and what is below comes into that
    /// one. A process that began a session of its own keeps it, and its chain lacks this one, as does the chain of one
    /// that began inside that. Any other comes into this session as soon as the one above it was in it, and is in it
    /// from then on, until it begins one of its own.
    private mutating func goThroughAgain(under top: ProcessKey, in session: SessionRoot, since began: Int) {
        var pass = Pass(session: session, since: began)
        // Everything a walk since found below it, also once the table let go of what lay between.
        var below: Set<ProcessKey> = [top]
        for (index, walk) in past.walks.enumerated() where walk.moment >= began {
            if let highest = walk.keys.lastIndex(where: below.contains) {
                below.formUnion(walk.keys[..<highest])
            }
            if walk.isPastLost, walk.keys.dropFirst().contains(where: below.contains) {
                goOnWeaker(.letGo)
            }
            var above = Place.elsewhere
            for key in walk.keys.reversed() {
                above = key == top ? .inIt : place(of: key, at: index, below: above, in: &pass)
            }
        }
        for key in pass.came.keys.sorted(by: Self.startsFirst) {
            if let first = pass.came[key], table.process(key) != nil || released.contains(key) {
                // Another program, read before this one, moved it into a session that it was in by a later walk.
                let other = past.stays[key]?.first { $0.walk > first && $0.session.map { $0 != session } ?? false }
                if let other, !past.isNoted(key, from: past.walks[first].moment, until: past.walks[other.walk].moment) {
                    goOnWeaker(.betweenMoments)
                }
                past.noteMoments(of: key)
                move(key, to: session, under: top, from: first)
            }
        }
        // A session goes on while its root runs another program. If it is that one again, the session began before. And
        // nothing was in the session of a process above before that one began it.
        let start = session.process == top ? 0 : past.start(of: session)
        if let first = past.walks.indices.dropFirst(start).first(where: {
            past.walks[$0].moment >= began && past.walks[$0].keys.contains(top)
        }), past.stay(of: top, at: first)?.session != session {
            past.rewrite(top, in: session, from: first)
        }
    }

    /// Where a process was by one walk: in the session found, in one that began in it, or in neither.
    private enum Place {
        case inIt, below, elsewhere
    }

    /// What going through the walks has found so far.
    private struct Pass {
        let session: SessionRoot
        /// The moment the program began.
        let since: Int
        /// The walk by which each process came into the session.
        var came: [ProcessKey: Int] = [:]
        /// The sessions that began in it, and in those.
        var began: Set<SessionRoot> = []
    }

    private mutating func place(of key: ProcessKey, at walk: Int, below above: Place, in pass: inout Pass) -> Place {
        if let stay = past.stay(of: key, at: walk), let own = stay.session, own.process == key, stay.walk == walk {
            // It began a session of its own at this walk. One that had exited before a new file knew its agent did not
            // itself: a walk past it did, after its answer was given. Had it been in the session found by then, it
            // would have been resolved from there.
            if pass.came[key] != nil, past.asked[key] ?? .max < walk {
                return .inIt
            }
            guard above != .elsewhere || pass.came[key] != nil else { return .elsewhere }
            pass.began.insert(own)
            // Which of the sessions it was the root of before began while the program ran is not told. Some may be told
            // of by a chain the memory keeps or by a member's answer alone.
            let known = Set(sessions.keys).union(memory.chains.keys).union(answers.values.compactMap(\.session))
            for root in known.union([own]) where root.process == key {
                doubtChain(of: root, lacking: pass.session)
            }
            if let first = pass.came.removeValue(forKey: key) {
                past.rewrite(key, in: pass.session, from: first, until: walk)
            }
            return .below
        }
        guard pass.came[key] == nil else { return .inIt }
        if let stay = past.stay(of: key, at: walk - 1), let kept = stay.session {
            let isBelow = pass.began.contains(kept)
            if above == .inIt {
                noteWhatIsNotExact(key, in: stay, at: walk, since: isBelow ? nil : pass.since)
            }
            return isBelow ? .below : .elsewhere
        }
        if above == .inIt {
            pass.came[key] = walk
        }
        return above
    }

    /// A process stays in the session it was in before this walk, though the one above it is in the session found. In
    /// two cases the document says that this is not exact.
    private mutating func noteWhatIsNotExact(
        _ key: ProcessKey, in stay: PastWalks.Stay, at walk: Int, since began: Int?
    ) {
        // This walk found it in another session: the memory kept nothing for it, only its own answer did.
        if let found = past.stay(of: key, at: walk), found.walk == walk, found.session != stay.session {
            goOnWeaker(.cutShort)
        }
        // Another program, read before this one, moved it into the session that it stays in.
        if let began, !past.isNoted(key, from: past.walks[stay.walk].moment, until: began) {
            goOnWeaker(.betweenMoments)
        }
    }

    /// A process was in a session from a walk on. Its own answer is worked out again if it came of that walk or a later
    /// one: if it came of an earlier one, only what the memory keeps for the process is corrected. So it is for one
    /// that the table let go of in this very moment: nothing asks for its answer any more, but a walk of this moment
    /// may still come to it.
    private mutating func move(_ key: ProcessKey, to session: SessionRoot, under top: ProcessKey, from walk: Int) {
        // In the session by that walk already, it would be where it is with the program known from the start: what came
        // since, such as a session of its own that a walk under a new file gave it, stays.
        guard past.stay(of: key, at: walk)?.session != session else { return }
        let last = past.stays[key]?.last?.session, isHeld = table.process(key) != nil
        past.rewrite(key, in: session, from: walk)
        let isAnswer = isHeld && past.asked[key].map { $0 >= walk } ?? false && answers[key]?.session != session
        guard isAnswer || last != session else { return }
        // What lay above it is what the model's own walk shows above the program that was read, and it is in doubt if
        // that one is. The memory never told of a change has no such doubt but for a drop.
        let line = lineage(of: top)
        let reach = line.end == .elsewhere ? nil : line.earliest
        memory.forget(key)
        memory.remember(key, startedIn: session, through: top, reach: reach)
        doubt.shadow.forget(key)
        doubt.shadow.remember(key, startedIn: session, through: top, reach: reach)
        past.moved.insert(key)
        guard isAnswer else {
            if isHeld {
                doubt.met.insert(PastWalks.cases[2])
            }
            return
        }
        doubt.met.insert(answers[key]?.session == nil ? PastWalks.cases[0] : PastWalks.cases[1])
        past.movedTo[key] = session
        if reported[key] == nil {
            let time = table.latest ?? EngineWorld.base
            reported[key] = Report(live: false, restated: true, isCorrection: true, time: time)
        }
    }

    /// A session that began below another keeps its chain, and says for good that it may be incomplete if it lacks that
    /// one, for as long as the table holds its root's record.
    private mutating func doubtChain(of own: SessionRoot, lacking session: SessionRoot) {
        guard table.process(own.process) != nil || released.contains(own.process) else { return }
        let told = answers.values.filter { $0.session == own }.map(\.enclosing)
        guard !(told + [sessions[own]?.chain, memory.chain(of: own)]).contains(where: {
            $0?.sessions.contains(session) == true
        }) else { return }
        doubt.met.insert(PastWalks.cases[3])
        memory.doubtChain(of: own)
        doubt.shadow.doubtChain(of: own)
        sessions[own]?.chain.isComplete = false
        past.doubted.insert(own)
    }
}

extension Attribution {
    /// The same answer, whose chain may be incomplete.
    var chainInDoubt: Attribution {
        var chain = enclosing
        chain?.isComplete = false
        return Attribution(
            process: process, actor: actor, enclosing: chain, link: link, walkEnd: walkEnd,
            responsibility: responsibility
        )
    }
}
