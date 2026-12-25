// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
@testable import SightFlows
import Testing

/// How long the pipeline remembers a session that runs in another person's login, so that none of the person's names
/// it: while it goes on, however many come after it, and then as one of the last ones.
struct SessionBookOthersTests {
    private static let theirs = MadeSession(root: MadeSession.root(20), owner: .known(MadeSession.another))

    /// The feed is open, and theirs runs. Then as many others as are remembered begin and end in the same login. The
    /// store was told of all of it: what waits to be taken back would clear the name of a session in the same batch.
    private static func benchWithMany() -> CoreBench {
        var bench = CoreBench()
        bench.tick()
        bench.subscribe()
        bench.subscribeToSessions([theirs.session])
        many(in: &bench, from: 1000)
        bench.commit()
        return bench
    }

    private static func many(in bench: inout CoreBench, from first: Int32) {
        for number in 0 ..< Int32(SessionBook.othersLimit) {
            let made = MadeSession(root: MadeSession.root(first + number), owner: .known(MadeSession.another))
            bench.tell(.ended(made.ended(lastSeen: 1, foundGone: 2).session, at: CoreBench.streamTime(2)))
        }
    }

    /// The feed tells of a session of the person's that was started inside theirs, and what the store then has of it.
    private static func inside(_ pid: Int32, in bench: inout CoreBench) throws -> FlowSession {
        var made = MadeSession(root: MadeSession.root(pid))
        made.chain = SessionChain(sessions: [theirs.root], leftOut: 0, isComplete: true)
        bench.tell(.opened(made.session, at: CoreBench.streamTime(bench.now)))
        bench.commit()
        return try #require(bench.sink.sessions[made.root])
    }

    /// The newest others are remembered once they are over, up to a limit.
    @Test func `how many others are remembered is limited, and the newest are`() {
        let bench = Self.benchWithMany()
        #expect(bench.core.sessions.others.count == SessionBook.othersLimit)
        #expect(bench.core.sessions.others.last == MadeSession.root(999 + Int32(SessionBook.othersLimit)))
        #expect(bench.core.sessions.others.first == MadeSession.root(1000), "theirs is not among them any more")
    }

    @Test func `one that goes on is not named, however many came after it`() throws {
        var bench = Self.benchWithMany()
        let row = try Self.inside(30, in: &bench)
        #expect(row.outer == nil && !row.isChainComplete)
        #expect(bench.sink.sessions.count == 1)
    }

    /// Its end is one more word of it, or a marker says that it is over by leaving it out.
    @Test(arguments: [false, true]) func `once it is over it is one of the last ones`(isToldOver: Bool) throws {
        var bench = Self.benchWithMany()
        bench.pass(5)
        if isToldOver {
            bench.tell(.ended(Self.theirs.ended(lastSeen: 4, foundGone: 5).session, at: CoreBench.streamTime(5)))
        } else {
            bench.subscribeToSessions()
        }
        let row = try Self.inside(30, in: &bench)
        #expect(row.outer == nil && !row.isChainComplete)
        #expect(bench.core.sessions.others.last == Self.theirs.root)
        #expect(bench.core.sessions.others.count == SessionBook.othersLimit)

        // The stated limit (store.md §15.9).
        Self.many(in: &bench, from: 2000)
        #expect(try Self.inside(31, in: &bench).outer == Self.theirs.root)
    }

    /// The store is asked again to take it back when a later word comes, which changes nothing there.
    @Test func `a later word of one that was let go of says again that it is not kept`() {
        var bench = Self.benchWithMany()
        bench.pass(5)
        bench.tell(.changed(Self.theirs.session, at: CoreBench.streamTime(5)))
        bench.commit()
        #expect(bench.sink.batches.flatMap(\.sessionsNotKept).count { $0 == Self.theirs.root } == 2)
        #expect(bench.sink.sessions.isEmpty && bench.core.sessions.others.last == Self.theirs.root)
    }
}
