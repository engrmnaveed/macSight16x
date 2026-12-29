// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// Every end the engine gives in the seeded streams after its subscriber lost one to four moments at once, held to when
/// the session really ended: in the same world, told to an engine that missed nothing (actors-and-agents §4, "Gaps").
///
/// The judge knows nothing of how an end is worked out. It asks only of sessions the world had, and only where the
/// world gives the end exactly: not where a change of registry file ended the session.
@Suite("Session engine: ends after lost moments")
struct SessionEndsAfterLostMomentsTests {
    /// What came of the ends of the streams.
    struct Tally {
        var ends = 0
        var exact = 0
        var exactAndWrong = 0
        var windowsThatMiss = 0
        /// The wrong ones that the one named limit does not explain.
        var unexplained: [String] = []

        mutating func judge(_ end: AgentSession.End, against ended: Date?) -> Bool {
            ends += 1
            exact += end.isExact ? 1 : 0
            guard ended.map({ $0 < end.lastSeen || $0 > end.foundGone }) ?? true else { return true }
            exactAndWrong += end.isExact ? 1 : 0
            windowsThatMiss += end.isExact ? 0 : 1
            return false
        }
    }

    @Test(arguments: 1 ... 4)
    func `an exact end is right and a window holds the end, but for the one limit`(lostMoments: Int) async {
        var tally = Tally()
        for seed in SessionEnginePropertyTests.seeds() {
            await Task.yield()
            let history = SessionStreamHistory(
                seed: seed, secondOpenings: false, lostMoments: lostMoments ... lostMoments
            )
            let (given, world) = Self.engines(history)
            for (root, session) in given.sessions {
                guard let end = session.end, let truth = world.sessions[root], truth.end?.isExact != false else {
                    continue
                }
                if !tally.judge(end, against: truth.end?.foundGone),
                   !Self.isExplained(root, end, given, world, history)
                {
                    tally.unexplained.append("seed \(seed), pid \(root.process.pid)")
                }
            }
        }
        print(
            "Ends after \(lostMoments) lost moments: \(tally.ends), exact \(tally.exact), exact and wrong",
            "\(tally.exactAndWrong), windows that miss the end \(tally.windowsThatMiss)"
        )
        #expect(tally.unexplained.isEmpty, "\(tally.unexplained.prefix(5))")
        let wrong = tally.exactAndWrong + tally.windowsThatMiss
        // What one lost moment did is all shown at the resync.
        #expect(lostMoments > 1 || wrong == 0, "\(wrong)")
        // The limit is rare, and the rule does not reach its aim by calling no end exact.
        #expect(wrong * 200 <= tally.ends, "\(wrong) of \(tally.ends)")
        #expect(tally.exact * 2 >= tally.ends, "\(tally.exact) of \(tally.ends)")
    }

    /// The engine that was given a stream, and one that was given the world whole, with no gap in it. Both keep every
    /// session and every exit, so that nothing but the lost moments tells them apart.
    static func engines(_ history: SessionStreamHistory) -> (given: Engine, world: Engine) {
        var limits = SessionEngineLimits()
        limits.keptAfterExit = .seconds(1_000_000)
        limits.endedSessionLimit = .max
        var given = Engine.fixture(limits: limits, opened: false)
        var world = Engine.fixture(limits: limits, opened: false)
        var next = 0
        for (index, event) in history.events.enumerated() {
            let steps = history.ownerSteps(after: index)
            given.apply(event)
            given.take(steps)
            guard let upTo = history.liveIndex[index] else { continue }
            for event in history.world.events[next ... upTo] {
                if case .gap = event {
                    world.settle()
                } else {
                    world.apply(event)
                }
            }
            next = upTo + 1
            world.take(steps)
        }
        given.settle()
        world.settle()
        return (given, world)
    }

    /// **The one limit.** A process that began inside a gap is placed by what the resync shows above it. Where the one
    /// that started it was gone by then, or ran another program, an agent's process gets a session of its own, and the
    /// one it was in ends without it: too early, never too late.
    static func isExplained(
        _ root: SessionRoot, _ end: AgentSession.End, _ given: Engine, _ world: Engine, _ history: SessionStreamHistory
    ) -> Bool {
        if let ended = world.sessions[root]?.end?.foundGone, ended <= end.foundGone {
            return false
        }
        return beganInsideAGap(history).contains { process in
            guard let placed = given.answer(for: process)?.attribution,
                  let was = world.answer(for: process)?.attribution
            else { return false }
            let sessions = (was.enclosing?.sessions ?? []) + [was.session].compactMap(\.self)
            return sessions.contains(root)
                && (placed.session != was.session || placed.enclosing?.sessions != was.enclosing?.sessions)
        }
    }

    /// The processes that a resync was the first to report.
    static func beganInsideAGap(_ history: SessionStreamHistory) -> Set<ProcessKey> {
        var known: Set<ProcessKey> = []
        var began: Set<ProcessKey> = []
        var isInResync = false
        for event in history.events {
            switch event {
            case let .appeared(process):
                if known.insert(process.key).inserted, isInResync {
                    began.insert(process.key)
                }
            case let .gap(gap): isInResync = isInResync || gap.reason.startsResync
            case .resynchronized: isInResync = false
            case .changed, .exited, .firstPassEnded: break
            }
        }
        return began
    }
}
