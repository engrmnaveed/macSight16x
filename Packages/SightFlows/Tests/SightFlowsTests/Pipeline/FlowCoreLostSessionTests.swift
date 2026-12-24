// SPDX-License-Identifier: Apache-2.0

@testable import SightFlows
import Testing

/// The session seam let go of too much to say whether a program is in a session, and says so. The session may have been
/// a browser's, so nothing says that the connection is not one's (store.md §15.9).
struct FlowCoreLostSessionTests {
    /// The same process, by an answer that may have lost its session.
    private static func lost(_ process: MadeProcess) -> MadeProcess {
        var process = process
        process.mayHaveLostSession = true
        return process
    }

    // MARK: - What waits

    /// The answer is final and names no session. The connection is held like any other whose question is open, and is
    /// counted apart whatever ended the wait.
    @Test(arguments: FlowCoreSessionTests.End.allCases)
    func `an answer that may have lost a session keeps nothing, and is counted apart`(end: FlowCoreSessionTests.End) {
        var (bench, flows) = CoreBench.handedOver(
            Self.lost(MadeProcess(pid: 10)), limits: FlowLimits(held: end == .room ? 1 : 1000)
        )
        bench.pass(8)
        #expect(bench.core.waiting.count == 1)
        #expect(bench.core.counts.farEndsNotKept.lost == 0)
        switch end {
        case .time: bench.pass(7)
        case .room: bench.send(.appeared(MadeFlow(2, .app(11), at: 106).record()))
        case .quitting: bench.quit()
        }
        bench.commit()
        #expect(bench.isFarEndKept(flows[0]) == false)
        #expect(!bench.wasFarEndStored(flows[0]))
        #expect(bench.row(flows[0])?.attribution.joinFlags == [.afterWait, .mayHaveLostSession])
        var expected = FlowCounts.FarEndsNotKept()
        expected.sessionMayBeLost = 1
        #expect(bench.core.counts.farEndsNotKept == expected)
        #expect(expected.lost == 1)
    }

    /// The doubt can end, as that of a changed registry does.
    @Test func `an answer in time that has lost nothing is enough`() {
        var (bench, flows) = CoreBench.handedOver(Self.lost(MadeProcess(pid: 10)))
        bench.pass(3)
        #expect(bench.core.waiting.count == 1)
        bench.add(MadeProcess(pid: 10))
        bench.pass(1)
        #expect(bench.core.waiting.isEmpty)
        bench.commit()
        #expect(bench.isFarEndKept(flows[0]) == true)
        #expect(bench.core.counts.farEndsNotKept == FlowCounts.FarEndsNotKept())
    }

    // MARK: - A listed browser

    /// Its own program says whose it is, so there is nothing to wait for, whether its signature was read or not.
    @Test(arguments: [0.0, 1000])
    func `a listed browser is one whatever session its answer may have lost`(signedAt: Double) {
        var browser = MadeProcess.browser(10)
        browser.signedAt = signedAt
        var (bench, flows) = CoreBench.handedOver(Self.lost(browser))
        #expect(bench.core.waiting.isEmpty)
        bench.commit()
        #expect(bench.isFarEndKept(flows[0]) == false)
        #expect(bench.core.counts.farEndsNotKept.browser == 1)
        #expect(bench.core.counts.farEndsNotKept.lost == 0)
    }

    /// An answer that names a browser counts though it is not the final one, also when it may have lost a session.
    @Test(arguments: FlowCoreTakeBackTests.Place.allCases)
    func `a listed browser's far end is taken back though its answer may have lost a session`(
        place: FlowCoreTakeBackTests.Place
    ) {
        var (bench, flows) = CoreBench.handedOver(MadeProcess(pid: 10, signedAt: 1000), isStored: place.isStored)
        #expect(bench.core.counts.farEndsKept.byPath == 1)
        if place.isOver {
            bench.end(flows[0])
        }
        var browser = MadeProcess.browser(10)
        browser.signedAt = 1000
        bench.add(Self.lost(browser))
        bench.pass(CoreBench.settled - bench.now)
        bench.commit()
        #expect(bench.isFarEndKept(flows[0]) == false)
        #expect(bench.wasFarEndStored(flows[0]) == place.isStored)
        #expect(bench.core.counts.farEndsTakenBack == (place.isStored ? .of(after: 1) : .of(before: 1)))
        #expect(bench.sink.refusals.isEmpty)
    }

    // MARK: - What was handed over

    /// It was written on an answer that was not the last one, and the last one may have lost its session: in doubt less
    /// is kept, open or over.
    @Test(arguments: FlowCoreTakeBackTests.Place.allCases)
    func `a far end goes when the final answer may have lost its session`(place: FlowCoreTakeBackTests.Place) {
        var (bench, flows) = CoreBench.handedOver(MadeProcess(pid: 10, signedAt: 110), isStored: place.isStored)
        #expect(bench.core.counts.farEndsKept.byPath == 1)
        if place.isOver {
            bench.end(flows[0])
        }
        bench.add(Self.lost(MadeProcess(pid: 10, signedAt: 110)))
        bench.pass(CoreBench.settled - bench.now)
        bench.commit()
        #expect(bench.isFarEndKept(flows[0]) == false)
        #expect(bench.wasFarEndStored(flows[0]) == place.isStored)
        #expect(bench.core.counts.farEndsTakenBack == (place.isStored ? .of(after: 1) : .of(before: 1)))
        #expect(bench.sink.refusals.isEmpty)
    }

    /// A connection waits to be written with its final answer, which had lost nothing. A later one of its process that
    /// may have is no news of it. Another connection of the process, still held or handed over on an answer that was
    /// not final, keeps nothing.
    @Test(arguments: [false, true])
    func `what had its final answer stays when a later one may have lost a session`(isOtherHandedOver: Bool) {
        var (bench, flows) = CoreBench.handedOver(MadeProcess(pid: 10))
        #expect(bench.core.queue.items.compactMap(\.opening?.attribution.joinFlags) == [[]])
        // The process has gone on into another program, whose signature is still to come.
        let other = MadeProcess(pid: 10, path: "/opt/example/bin/other-tool", signedAt: 110)
        bench.add(isOtherHandedOver ? other : Self.lost(other))
        flows.append(MadeFlow(2, MadeProcess(pid: 10), at: 107))
        bench.look(.appeared(flows[1].record()))
        bench.pass(1)
        #expect(bench.core.waiting.count == (isOtherHandedOver ? 0 : 1))
        bench.add(Self.lost(other))
        bench.pass(CoreBench.settled - bench.now)
        #expect(bench.row(flows[0]) == nil, "it still waits")
        #expect(bench.core.queue.items.first?.opensWithFarEnd == true)
        bench.pass(20)
        bench.commit()
        #expect(flows.map { bench.isFarEndKept($0) } == [true, false])
        #expect(bench.core.counts.farEndsTakenBack == .of(before: isOtherHandedOver ? 1 : 0))
        #expect(bench.core.counts.farEndsNotKept.sessionMayBeLost == (isOtherHandedOver ? 0 : 1))
        #expect(bench.sink.refusals.isEmpty)
    }
}
