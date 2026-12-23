// SPDX-License-Identifier: Apache-2.0

import Darwin
@testable import S1Lab
@testable import S1Shared
import Testing

/// `hold`'s plan, its schedule and its counts, with no socket.
struct HoldPlanTests {
    static let msec = Nanoseconds.millisecond

    @Test func `the sixteen connections hold every family, traffic and closing order twice, and neighbors differ`() {
        #expect(Hold.shapes.count == 16)
        for family in [Family.ipv4, .ipv6] {
            for idle in [true, false] {
                for end in HoldEnd.allCases {
                    let shape = Hold.Shape(family: family, idle: idle, firstToClose: end)
                    #expect(Hold.shapes.count { $0 == shape } == 2, "\(shape)")
                }
            }
        }
        #expect(zip(Hold.shapes, Hold.shapes.dropFirst()).allSatisfy { $0 != $1 })
        // The filter keeps a row for each, with room left.
        #expect(Hold.shapes.count < LabRows.capacity)
    }

    @Test func `the plans are fixed, and the length is held to its range`() {
        let loopback = Hold.Plan.make(remote: false, seconds: 20)
        #expect(loopback.durationNs == 20 * Nanoseconds.second && loopback.paceNs == 100 * Self.msec)
        #expect(loopback.schedule(idle: false, startNs: 0).count == 201)
        #expect(loopback.schedule(idle: true, startNs: 0).count == 2)
        #expect(loopback.exchangeTimeoutNs == 30 * Nanoseconds.second)
        // One request every five seconds: nineteen in ninety seconds, the first and the last among them.
        let remote = Hold.Plan.make(remote: true, seconds: 90)
        #expect(remote.paceNs == 5 * Nanoseconds.second && remote.schedule(idle: false, startNs: 0).count == 19)
        #expect(Hold.Plan.make(remote: true, seconds: 0).seconds == 5)
        #expect(Hold.Plan.make(remote: false, seconds: 9999).seconds == 300)
    }

    @Test func `exchanges are due at the pace from the start, the idle connection's at both ends of the run`() {
        let paced = HoldSchedule(startNs: 1000, durationNs: 500, paceNs: 100)
        #expect((0 ..< paced.count).map(paced.dueNs) == [1000, 1100, 1200, 1300, 1400, 1500])
        let idle = HoldSchedule(startNs: 1000, durationNs: 500, paceNs: 500)
        #expect((0 ..< idle.count).map(idle.dueNs) == [1000, 1500])
        // A run that is not a whole number of paces makes its last exchange at the last one inside it.
        #expect(HoldSchedule(startNs: 0, durationNs: 22, paceNs: 5).count == 5)
        // No plan divides by nothing.
        #expect(HoldSchedule(startNs: 0, durationNs: 0, paceNs: 0).count == 1)
    }

    /// After exchange `index`, at `nowNs`, the exchange to make next.
    struct Step: Sendable {
        var index: Int
        var nowNs: UInt64
        var next: Int?
    }

    @Test(arguments: [
        // In time: the next one.
        Step(index: 0, nowNs: 1001, next: 1), Step(index: 1, nowNs: 1150, next: 2),
        // Exactly when one is due: that one.
        Step(index: 1, nowNs: 1200, next: 2),
        // After a wait past the ones due at 1200 and 1300: the one at 1400, with none made up for.
        Step(index: 1, nowNs: 1301, next: 4),
        // Past the end of the run: the last, which is never left out.
        Step(index: 1, nowNs: 9000, next: 5), Step(index: 4, nowNs: 1401, next: 5),
        // Before the start, which a clock that only goes forward does not give.
        Step(index: 0, nowNs: 10, next: 1),
        // After the last: none.
        Step(index: 5, nowNs: 1501, next: nil), Step(index: 5, nowNs: 9000, next: nil),
    ])
    func `an exchange that took long leaves out those it covered, never the last`(step: Step) {
        let schedule = HoldSchedule(startNs: 1000, durationNs: 500, paceNs: 100)
        #expect(schedule.next(after: step.index, nowNs: step.nowNs) == step.next)
    }

    @Test func `the tally keeps the longest exchange, when it began, and the longest gap`() {
        let schedule = HoldSchedule(startNs: 100 * Self.msec, durationNs: 1000 * Self.msec, paceNs: 100 * Self.msec)
        var tally = HoldTally(Hold.Shape(family: .ipv4, idle: false, firstToClose: .client), schedule)
        #expect(tally.record.outcome == .notConnected && tally.record.exchangesPlanned == 11)
        tally.exchanged(beganNs: 100 * Self.msec, endedNs: 101 * Self.msec)
        #expect(tally.record.longestGapNs == 0)
        tally.exchanged(beganNs: 200 * Self.msec, endedNs: 285 * Self.msec)
        tally.exchanged(beganNs: 300 * Self.msec, endedNs: 302 * Self.msec)
        #expect(tally.record.exchangesMade == 3)
        #expect(tally.record.longestExchangeNs == 85 * Self.msec && tally.record.longestExchangeAtMs == 100)
        #expect(tally.record.longestGapNs == 184 * Self.msec)
    }

    @Test(arguments: [
        (LoopbackSocket.Ending.finished, HoldOutcome.lived),
        (.closedByPeer, .closedByPeer),
        (.timedOut, .stalled),
        (.failed(ECONNRESET), .failed),
    ])
    func `each way a connection ends has its own name, and an error its number`(
        ending: LoopbackSocket.Ending, outcome: HoldOutcome
    ) {
        let schedule = HoldSchedule(startNs: 0, durationNs: 10, paceNs: 1)
        var tally = HoldTally(remote: schedule)
        tally.end(ending, openNs: 7)
        #expect(tally.record.outcome == outcome && tally.record.openNs == 7)
        #expect(tally.record.errorCode == (outcome == .failed ? ECONNRESET : nil))
        // The far end of the remote connection is not seen: its counts are absent, never zero.
        #expect(tally.record.serverReceivedBytes == nil && tally.record.serverSentBytes == nil)
    }

    @Test func `the ends close in the order the shape gives`() {
        let ends = Hold.Ends(client: 7, server: 8, madeNs: 0)
        #expect(ends.closing(first: .client) == (7, 8))
        #expect(ends.closing(first: .server) == (8, 7))
    }
}

/// `hold` on the loopback interface, for real: 127.0.0.1 and ::1 only, on ports the system picks. The runs are a
/// fraction of a second long, and nothing here asserts that this Mac is fast.
@Suite(.timeLimit(.minutes(10)))
struct HoldTests {
    static let msec = Nanoseconds.millisecond
    static let plan = Hold.Plan(seconds: 0, durationNs: 400 * msec, paceNs: 40 * msec)

    /// Both ends of a connection of the test's own.
    static func ends() throws -> Hold.Ends {
        let listener = try #require(LoopbackSocket.bound(.ipv4, .tcp, port: 0))
        defer { close(listener.descriptor) }
        return try #require(Hold.connect(.ipv4, to: listener, untilNs: uptimeNanoseconds() + 5 * Nanoseconds.second))
    }

    @Test func `every connection lives, in its order, with the same bytes counted at both ends`() async throws {
        let record = try #require(await Hold.run(Self.plan, port: 0))
        #expect(record.target == .loopback && record.paceMs == 40 && record.exchangeTimeoutMs == 30000)
        #expect(record.connections.map(\.family) == Hold.shapes.map(\.family))
        #expect(record.connections.map(\.idle) == Hold.shapes.map(\.idle))
        #expect(record.connections.map(\.firstToClose) == Hold.shapes.map(\.firstToClose))
        for one in record.connections {
            #expect(one.outcome == .lived && one.errorCode == nil && one.otherEndSawClose == true)
            #expect(one.exchangesPlanned == (one.idle ? 2 : 11))
            // An overloaded Mac may leave some out, but never the first or the last.
            #expect(one.exchangesMade >= 2 && one.exchangesMade <= one.exchangesPlanned)
            let bytes = UInt64(one.exchangesMade) * Hold.messageBytes
            #expect(one.clientSentBytes == bytes && one.clientReceivedBytes == bytes)
            #expect(one.serverReceivedBytes == bytes && one.serverSentBytes == bytes)
            #expect(one.openNs >= Self.plan.durationNs && one.longestExchangeNs > 0)
            // How long a gap is depends on when this Mac runs the thread; the tally's own test holds the exact number.
            #expect(one.longestGapNs > 0 && one.longestGapNs <= one.openNs)
        }
    }

    @Test(arguments: [Family.ipv4, .ipv6])
    func `a port that is taken on either family fails the setup`(family: Family) async throws {
        let holder = try #require(LoopbackSocket.bound(family, .tcp, port: 0))
        defer { close(holder.descriptor) }
        #expect(await Hold.run(Self.plan, port: holder.port) == nil)
    }

    @Test func `a run can follow another at once on the same port`() async throws {
        // Connections the server's end closed first linger on the port; the next run must still be able to bind it.
        let short = Hold.Plan(seconds: 0, durationNs: 50 * Self.msec, paceNs: 50 * Self.msec)
        var first: UInt16?
        for _ in 0 ..< 5 where first == nil {
            let four = try #require(LoopbackSocket.bound(.ipv4, .tcp, port: 0))
            close(four.descriptor)
            if await Hold.run(short, port: four.port) != nil {
                first = four.port
            }
        }
        let port = try #require(first)
        let again = try #require(await Hold.run(short, port: port))
        #expect(again.connections.allSatisfy { $0.outcome == .lived })
    }

    @Test(arguments: HoldEnd.allCases)
    func `the end the shape names is the one that closes first`(first: HoldEnd) throws {
        let ends = try Self.ends()
        // A second descriptor keeps the server's end open after `keep` closes its own. So the client's end sees no
        // close when the server's is the first, and the server's end sees one when the client's is.
        let spare = dup(ends.server)
        defer { close(spare) }
        let plan = Hold.Plan(seconds: 0, durationNs: 50 * Self.msec, paceNs: 50 * Self.msec)
        let shape = Hold.Shape(family: .ipv4, idle: false, firstToClose: first)
        let record = Hold.keep(ends, shape, plan, startNs: uptimeNanoseconds())
        #expect(record.outcome == .lived)
        #expect(record.otherEndSawClose == (first == .client))
    }

    @Test(arguments: [true, false])
    func `a connection closed before its time is found while it is quiet`(idle: Bool) async throws {
        let ends = try Self.ends()
        // Longer than the test may take: only finding the close ends it.
        let plan = Hold.Plan(seconds: 0, durationNs: 300 * Nanoseconds.second, paceNs: 100 * Nanoseconds.second)
        let shape = Hold.Shape(family: .ipv4, idle: idle, firstToClose: .client)
        // The connection's one exchange is made here, before anything can close it, and `keep`'s first is due long
        // after the test has ended. So the wait is quiet whenever the thread starts, and the close is found whether it
        // comes during the wait or was there before it.
        var earlier = HoldTally(shape, plan.schedule(idle: idle, startNs: uptimeNanoseconds()))
        #expect(Hold.exchange(ends, timeoutNs: 30 * Nanoseconds.second, &earlier) == .finished)
        let start = uptimeNanoseconds() + 100 * Nanoseconds.second
        async let kept = onThread { Hold.keep(ends, shape, plan, startNs: start) }
        try await Task.sleep(for: .milliseconds(200))
        // Not a close: the descriptors are `keep`'s to close.
        shutdown(ends.server, SHUT_WR)
        let record = await kept
        #expect(record.outcome == .closedByPeer && record.errorCode == nil && record.otherEndSawClose == nil)
        #expect(record.exchangesMade == 0)
    }

    @Test func `an exchange that does not finish in time is a stall, and its bytes are still counted`() throws {
        // The client of one connection with the server's end of another, so that what is sent never arrives.
        let one = try Self.ends()
        let other = try Self.ends()
        defer {
            close(one.server)
            close(other.client)
        }
        let crossed = Hold.Ends(client: one.client, server: other.server, madeNs: uptimeNanoseconds())
        var plan = Self.plan
        plan.exchangeTimeoutNs = 50 * Self.msec
        let record = Hold.keep(crossed, Hold.shapes[0], plan, startNs: uptimeNanoseconds())
        #expect(record.outcome == .stalled && record.exchangesMade == 0)
        #expect(record.clientSentBytes == Hold.messageBytes)
        #expect(record.serverReceivedBytes == 0 && record.serverSentBytes == 0 && record.clientReceivedBytes == 0)
    }

    @Test func `a socket's error is kept with its number`() throws {
        let ends = try Self.ends()
        defer {
            close(ends.client)
            close(ends.server)
        }
        shutdown(ends.client, SHUT_WR)
        let deadline = uptimeNanoseconds() + 5 * Nanoseconds.second
        let sent = LoopbackSocket.sending(ends.client, count: 1, untilNs: deadline)
        #expect(sent.bytes == 0 && sent.ending == .failed(EPIPE))
        let read = LoopbackSocket.receiving(ends.server, count: 1, untilNs: deadline)
        #expect(read.bytes == 0 && read.ending == .closedByPeer)
        #expect(LoopbackSocket.receiving(ends.client, count: 1, untilNs: uptimeNanoseconds()).ending == .timedOut)
    }

    @Test func `a quiet connection that stays open is waited on to the deadline, and a stray byte is not passed over`()
        throws
    {
        let ends = try Self.ends()
        defer {
            close(ends.client)
            close(ends.server)
        }
        let deadline = uptimeNanoseconds() + 150 * Self.msec
        #expect(LoopbackSocket.quiet(ends.client, ends.server, untilNs: deadline) == nil)
        #expect(uptimeNanoseconds() >= deadline)
        #expect(LoopbackSocket.send(ends.client, count: 1, untilNs: uptimeNanoseconds() + Nanoseconds.second) == 1)
        let found = LoopbackSocket.quiet(
            ends.client, ends.server, untilNs: uptimeNanoseconds() + 30 * Nanoseconds.second
        )
        #expect(found == .failed(EBADMSG))
    }
}
