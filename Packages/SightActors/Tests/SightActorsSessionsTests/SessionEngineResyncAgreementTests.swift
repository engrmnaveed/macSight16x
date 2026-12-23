// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// A stream whose subscriber fell behind, and the same world without falling behind, over the seeded streams: after
/// each resync's marker the engine given the first agrees with the engine given the second (actors-and-agents §4, "A
/// resync"). What the world did while the subscriber was behind is one moment, the resync's, so the resync can show
/// all of it.
///
/// Both sides are this engine: it is held to itself on a second stream, not to an independent statement of the rules
/// (the property test's reference model is that, though it runs on the same table, memory, resolver and
/// `AgentSession.Gaps`), so a mistake both runs share passes. Every lost moment is the gap's end, so a window whose
/// start is wrong passes too: the table tests hold those (`SessionEngineResyncTests`).
///
/// They agree on every session, its life, members, project, host and nesting, and on every answer. Where the resync
/// cannot tell, the engine that fell behind says less, never more: no start where the other saw one, a chain that may
/// be incomplete where the other's is complete, and an end that is a window around the other's.
@Suite("Session engine: a resync agrees with the same world without falling behind")
struct SessionEngineResyncAgreementTests {
    @Test func `after every resync's marker, the engine agrees with the same world that did not fall behind`() async {
        var differences: [String] = []
        var compared = 0
        for drawn in SessionEnginePropertyTests.histories {
            await Task.yield()
            // The world without falling behind is one stream, never opened again: a seed's streams without second
            // openings.
            let history = drawn.hasSecondOpenings
                ? SessionStreamHistory(seed: drawn.seed, secondOpenings: false) : drawn
            // With room for every process, so that none is dropped: the two engines need not use the memory in the same
            // order, so a full memory could drop different ones.
            var limits = history.limits
            limits.memoryCapacity = nil
            var given = Engine.fixture(limits: limits, opened: false)
            var live = Engine.fixture(limits: limits, opened: false)
            var next = 0
            for (index, event) in history.events.enumerated() {
                given.apply(event)
                let steps = history.ownerSteps(after: index)
                guard let upTo = history.liveIndex[index] else {
                    given.take(steps)
                    continue
                }
                while next <= upTo {
                    live.apply(history.world.events[next])
                    next += 1
                }
                if history.markers.contains(index) {
                    // The world without falling behind ends that moment once nothing more of it comes.
                    var settled = live
                    settled.settle()
                    if let problem = Self.disagreement(given, settled) {
                        differences.append("seed \(history.seed), event \(index): \(problem)")
                        break
                    }
                    compared += 1
                }
                given.take(steps)
                live.take(steps)
            }
        }
        #expect(differences.isEmpty, "\(differences.prefix(5))")
        #expect(compared >= SessionEnginePropertyTests.histories.count, "\(compared) markers compared")
    }

    /// How the engine that fell behind disagrees with the one that did not, or `nil`.
    static func disagreement(_ given: Engine, _ live: Engine) -> String? {
        if Set(given.sessions.keys) != Set(live.sessions.keys) {
            return "they keep other sessions"
        }
        for (root, session) in given.sessions {
            guard let other = live.sessions[root] else { continue }
            if let problem = Self.disagreement(session, other) {
                return problem
            }
        }
        if Set(given.tracked.keys) != Set(live.tracked.keys) {
            return "they answer for other processes"
        }
        for (key, tracked) in given.tracked {
            guard let other = live.tracked[key] else { continue }
            let (mine, theirs) = (tracked.answer, other.answer)
            if mine.session != theirs.session || mine.enclosing?.sessions != theirs.enclosing?.sessions
                || mine.enclosing?.leftOut != theirs.enclosing?.leftOut
            {
                return "the answers differ"
            }
            if mine.enclosing?.isComplete == true, theirs.enclosing?.isComplete == false {
                return "an answer's chain reads complete where the other's does not"
            }
        }
        if given.memory.entries != live.memory.entries {
            return "the memories differ"
        }
        return nil
    }

    /// How a session the engine that fell behind keeps disagrees with the same session the other keeps, or `nil`.
    static func disagreement(_ session: AgentSession, _ other: AgentSession) -> String? {
        var mine = SessionReferenceModel.Expected(session)
        let theirs = SessionReferenceModel.Expected(other)
        if mine.firstSeenIsStart, !theirs.firstSeenIsStart {
            return "a start where the other saw none"
        }
        if mine.chain.isComplete, !theirs.chain.isComplete {
            return "a chain complete where the other's is not"
        }
        switch (session.end, other.end) {
        case (nil, nil):
            break
        case let (.some(end), .some(seen)):
            if end.isExact ? end != seen : end.lastSeen > seen.lastSeen || end.foundGone < seen.foundGone {
                return "an end that is not a window around the other's"
            }
        default:
            return "one ended and the other did not"
        }
        if mine.gaps.count < theirs.gaps.count {
            return "fewer gaps counted than where nothing fell behind"
        }
        // What the resync cannot tell: whether it saw the start, what was active, the end's exact window, and whether
        // the chain is whole; and the gap before it, which the other never had.
        mine.firstSeenIsStart = theirs.firstSeenIsStart
        mine.latestActivity = theirs.latestActivity
        mine.end = theirs.end
        mine.chain.isComplete = theirs.chain.isComplete
        mine.gaps = theirs.gaps
        if mine != theirs {
            return "a session differs: \(SessionReferenceModel.Expected.difference(mine, theirs))"
        }
        return nil
    }
}
