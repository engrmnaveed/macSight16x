// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// What waits to be written: in order, and gone only once the store has it.
struct FlowQueueTests {
    private static func item(_ number: Int) throws -> FlowItem {
        try .exit(FlowProcessExit(
            process: MadeProcess(pid: Int32(number)).key, time: Fixture.time(Double(number)), isExact: true
        ))
    }

    private static func queue(_ count: Int, batch: Int = 4) throws -> FlowQueue {
        var queue = FlowQueue(limit: 100, batch: batch)
        for number in 0 ..< count {
            try queue.append(item(number))
        }
        return queue
    }

    private static func numbers(_ items: some Sequence<FlowItem>) -> [Int32] {
        items.compactMap { item in
            guard case let .exit(exit) = item else { return nil }
            return exit.process.pid
        }
    }

    @Test func `a batch is the first items, and they stay until it is written`() throws {
        var queue = try Self.queue(6)
        #expect(queue.isBatchFull)
        #expect(Self.numbers(queue.take()) == [0, 1, 2, 3])
        try queue.append(Self.item(6))
        #expect(queue.items.count == 7)
        queue.finishFailed()
        #expect(Self.numbers(queue.take()) == [0, 1, 2, 3])
        queue.finishWritten()
        #expect(Self.numbers(queue.items) == [4, 5, 6])
        #expect(!queue.isBatchFull)
    }

    /// Item 5 of 8 is refused whenever it is in a batch. Every other one is written, each once and in order.
    @Test func `what is refused is found by halves`() throws {
        var queue = try Self.queue(8, batch: 8)
        var written: [Int32] = []
        var left: [Int32] = []
        var tries = 0
        while !queue.items.isEmpty {
            tries += 1
            let batch = Self.numbers(queue.take())
            if batch.contains(5) {
                left += Self.numbers([queue.finishRefused()].compactMap(\.self))
            } else {
                written += batch
                queue.finishWritten()
            }
        }
        #expect(written == [0, 1, 2, 3, 4, 6, 7])
        #expect(left == [5])
        #expect(tries <= 9)
    }

    @Test func `the changes of one connection can be taken out`() throws {
        var queue = FlowQueue(limit: 100, batch: 4)
        let flows = (1 ... 2).map { MadeFlow($0, MadeProcess(pid: 1)) }
        for flow in [flows[0], flows[1], flows[0]] {
            let facts = try FlowFacts(flow.record(), sighted: true) { $0 }
            queue.append(.change(.updated(facts), actor: nil))
        }
        queue.removeChanges(of: flows[0].id)
        #expect(queue.items.map(\.connection) == [flows[1].id])
    }

    /// The ticket's bound for the queue is 16 MB: its items' own size, and what they point to for the largest usual
    /// one, an opening with a path and a name of each kind.
    @Test func `an item is small enough for a full queue to stay within its bound`() {
        let limits = FlowLimits()
        #expect(MemoryLayout<FlowItem>.stride * limits.queue <= 16 * 1024 * 1024)
        // Also with a revision over the limit for every connection a provider may have open and every one remembered,
        // were they all to turn out a browser's while the queue is full.
        let most = limits.queue + ProviderStream.openRecordLimit + limits.ended
        #expect(MemoryLayout<FlowItem>.stride * most <= 16 * 1024 * 1024)
    }

    // MARK: - Far ends taken back

    private struct Waiting {
        let opened: FlowItem
        let updated: FlowItem
        let takenBack: FlowItem

        init(_ number: Int, keepsFarEnd: Bool = false) throws {
            let process = MadeProcess(pid: Int32(number), signedAt: nil)
            let facts = try FlowFacts(MadeFlow(number, process).record(), sighted: true) { $0 }
            let joiner = FlowJoiner(personUserID: 501, agents: .none)
            let answer = process.answer(at: 0)
            let given = try joiner.attribution(of: .known(process.key), answer, .init(joinFlags: []))
            opened = try .change(.opened(FlowOpening(
                run: FlowRunID(rawValue: 1), facts: facts, attribution: given, destination: facts.destination
            )), actor: given.actor.key)
            updated = .change(.updated(facts), actor: given.actor.key)
            takenBack = try .change(.revised(FlowRevision(
                connection: facts.connection,
                attribution: joiner.attribution(of: .known(process.key), answer, .init(joinFlags: .revised)),
                keepsFarEnd: keepsFarEnd
            )), actor: given.actor.key)
        }
    }

    /// Whether each change that waits says where its connection goes.
    private static func farEnds(_ queue: FlowQueue) -> [Bool] {
        queue.items.compactMap { item in
            switch item {
            case let .change(.opened(opening), _): !opening.facts.isFarEndNotKept
            case let .change(.updated(facts), _): !facts.isFarEndNotKept
            default: nil
            }
        }
    }

    /// The first is taken back, the second is only revised, and nothing is said of the third.
    @Test func `what is taken back leaves the queue without its far end, and nothing else does`() throws {
        let flows = try [Waiting(1), Waiting(2, keepsFarEnd: true), Waiting(3)]
        var queue = FlowQueue(limit: 100, batch: 3)
        for flow in flows {
            queue.append(flow.opened)
        }
        for flow in flows {
            queue.append(flow.updated)
        }
        queue.append(flows[0].takenBack)
        queue.append(flows[1].takenBack)
        #expect(queue.takeBackFarEnds() == 1)
        #expect(Self.farEnds(queue) == [false, true, true, false, true, true])
        #expect(queue.takeBackFarEnds() == 0, "it was done")
    }

    /// The later records of a connection say what its row says, or the store would refuse them.
    @Test func `what is being written stays, and its later records with it`() throws {
        let flow = try Waiting(1)
        var queue = FlowQueue(limit: 100, batch: 1)
        queue.append(flow.opened)
        queue.append(flow.updated)
        #expect(queue.take().count == 1)
        queue.append(flow.takenBack)
        #expect(queue.takeBackFarEnds() == 0)
        #expect(Self.farEnds(queue) == [true, true])
        queue.finishFailed()
        #expect(queue.takeBackFarEnds() == 1)
        #expect(Self.farEnds(queue) == [false, false])
        // Were it written instead, its later record would wait as it is.
        queue = FlowQueue(limit: 100, batch: 1)
        queue.append(flow.updated)
        queue.append(flow.takenBack)
        #expect(queue.takeBackFarEnds() == 0)
        #expect(Self.farEnds(queue) == [true])
    }

    @Test func `an item prints nothing observed`() throws {
        #expect(try String(describing: Self.item(1)) == FlowItem.placeholder)
    }
}

/// The connections that are held, the oldest first.
struct FlowWaitingTests {
    private static func held(
        _ number: Int,
        source: ConnectionProviderID = .sampling,
        pid: Int32 = 1
    ) throws -> HeldFlow {
        let flow = MadeFlow(number, MadeProcess(pid: pid), source: source)
        let record = flow.record()
        return try HeldFlow(
            facts: FlowFacts(record, sighted: record.sighted) { $0 },
            readBefore: Fixture.time(Double(number)),
            since: .seconds(number),
            isInsideProcessGap: false
        )
    }

    /// Every way they can go: from the front, from the middle, and all of them.
    @Test func `the oldest is found again whichever goes`() throws {
        var waiting = FlowWaiting()
        for number in 1 ... 6 {
            let source: ConnectionProviderID = number.isMultiple(of: 2) ? .contentFilter : .sampling
            try waiting.hold(Self.held(number, source: source, pid: number <= 3 ? 1 : 2))
        }
        #expect(waiting.oldest?.since == .seconds(1))
        #expect(waiting.readBefore(.contentFilter) == Fixture.time(2))
        #expect(waiting.connections(of: .sampling).count == 3)
        #expect(waiting.connections(of: MadeProcess(pid: 1).key) == (1 ... 3).map { MadeFlow($0, nil).id })

        #expect(waiting.release(MadeFlow(2, nil).id) != nil)
        #expect(waiting.release(MadeFlow(2, nil).id) == nil)
        #expect(waiting.oldest?.since == .seconds(1))
        #expect(waiting.readBefore(.contentFilter) == Fixture.time(4))
        #expect(waiting.release(MadeFlow(1, nil).id) != nil)
        #expect(waiting.oldest?.since == .seconds(3))
        for number in 3 ... 6 {
            #expect(waiting.release(MadeFlow(number, nil).id) != nil)
        }
        #expect(waiting.isEmpty)
        #expect(waiting.oldest == nil)
        #expect(waiting.readBefore(.sampling) == nil)
        #expect(waiting.connections(of: MadeProcess(pid: 1).key).isEmpty)
        try waiting.hold(Self.held(7))
        #expect(waiting.oldest?.since == .seconds(7))
    }
}
