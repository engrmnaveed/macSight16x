// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// Every end the engine gives in the seeded streams after its subscriber lost one to four moments at once, held to when
/// the session really ended: in the same world, told to an engine that missed nothing (actors-and-agents §4, "An end
/// after a gap").
///
/// The judge knows nothing of how an end is worked out. It asks only of sessions the world had, and only where the
/// world gives the end exactly: not where a change of registry file ended the session.
@Suite("Session engine: ends after lost moments")
struct SessionEndsAfterLostMomentsTests {
    /// What came of the ends of some streams.
    struct Tally {
        var ends = 0
        var exact = 0
        var exactAndWrong = 0
        var windowsThatMiss = 0
        /// The wrong ones, of either form, that come after the true end. The others come before it.
        var tooLate = 0
        /// The wrong ones that no process placed in another session explains.
        var unexplained: [String] = []

        var wrong: Int {
            exactAndWrong + windowsThatMiss
        }
    }

    @Test(arguments: 1 ... 4)
    func `an exact end is right and a window holds the end, but where a process is misplaced`(lostMoments: Int) async {
        let seeds = SessionEnginePropertyTests.seeds()
        let tally = await Self.tally(seeds, lostMoments: lostMoments)
        print(
            "Ends after \(lostMoments) lost moments: \(tally.ends), exact \(tally.exact), exact and wrong",
            "\(tally.exactAndWrong), windows that miss the end \(tally.windowsThatMiss), too late \(tally.tooLate)"
        )
        #expect(tally.unexplained.isEmpty, "\(tally.unexplained.prefix(5))")
        // What one lost moment did is all shown at the resync.
        #expect(lostMoments > 1 || tally.wrong == 0, "\(tally.wrong)")
        // A share says nothing over a few seeds.
        guard seeds.count >= SessionEnginePropertyTests.defaultCount else { return }
        // The wrong ones are rare, and the rule does not reach its aim by calling no end exact.
        #expect(tally.wrong * 200 <= tally.ends, "\(tally.wrong) of \(tally.ends)")
        #expect(tally.exact * 2 >= tally.ends, "\(tally.exact) of \(tally.ends)")
    }

    /// A stream with a wrong end of a kind that the usual seeds do not come to.
    struct RareEnd {
        var seed: UInt64
        var lostMoments: Int
        var isTooLate: Bool
    }

    @Test(arguments: [
        // A process of a session that came and went inside the gap.
        RareEnd(seed: 1101, lostMoments: 3, isTooLate: true),
        RareEnd(seed: 2986, lostMoments: 3, isTooLate: true),
        // One told of only after the gap.
        RareEnd(seed: 1584, lostMoments: 4, isTooLate: false),
        RareEnd(seed: 2022, lostMoments: 4, isTooLate: false),
        RareEnd(seed: 2086, lostMoments: 4, isTooLate: false),
    ])
    func `a wrong end of a rarer kind has its misplaced process too`(rare: RareEnd) async {
        let tally = await Self.tally(rare.seed ..< rare.seed + 1, lostMoments: rare.lostMoments)
        #expect(tally.wrong > 0)
        #expect(tally.tooLate == (rare.isTooLate ? 1 : 0))
        #expect(tally.unexplained.isEmpty, "\(tally.unexplained)")
    }

    /// Judges every end of the streams of these seeds.
    static func tally(_ seeds: Range<UInt64>, lostMoments: Int) async -> Tally {
        var tally = Tally()
        for seed in seeds {
            await Task.yield()
            let (given, world) = engines(SessionStreamHistory(
                seed: seed, secondOpenings: false, lostMoments: lostMoments ... lostMoments
            ))
            for (root, session) in given.sessions {
                guard let end = session.end, let truth = world.sessions[root], truth.end?.isExact != false else {
                    continue
                }
                tally.ends += 1
                tally.exact += end.isExact ? 1 : 0
                let ended = truth.end?.foundGone ?? .distantFuture
                guard ended < end.lastSeen || ended > end.foundGone else { continue }
                tally.exactAndWrong += end.isExact ? 1 : 0
                tally.windowsThatMiss += end.isExact ? 0 : 1
                tally.tooLate += ended < end.lastSeen ? 1 : 0
                if !isExplained(session, isTooEarly: ended > end.foundGone, given, world) {
                    tally.unexplained.append("seed \(seed), pid \(root.process.pid)")
                }
            }
        }
        return tally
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

    /// Whether a gap hid which session a process is in, and the wrong end goes by that. The shortest stream of each
    /// kind is a known issue (`SessionEngineEndAfterGapTests`).
    ///
    /// - **Too early:** the world has a process in the session that the engine places elsewhere.
    /// - **Too late:** the engine has a process in the session that the world places elsewhere. Only where no gap
    ///   counts against the session: against any other the rule itself stands, whoever seems to be in it.
    static func isExplained(_ session: AgentSession, isTooEarly: Bool, _ given: Engine, _ world: Engine) -> Bool {
        guard isTooEarly || session.gaps.latest == nil else { return false }
        return given.tracked.keys.contains { process in
            guard let placed = given.answer(for: process)?.attribution,
                  let was = world.answer(for: process)?.attribution
            else { return false }
            let inIt = isTooEarly ? was : placed
            return (inIt.session == session.root || inIt.enclosing?.sessions.contains(session.root) == true)
                && (placed.session != was.session || placed.enclosing?.sessions != was.enclosing?.sessions)
        }
    }
}
