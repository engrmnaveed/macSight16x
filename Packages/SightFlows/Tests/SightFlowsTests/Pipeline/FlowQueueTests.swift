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
        #expect(MemoryLayout<FlowItem>.stride * FlowLimits().queue <= 16 * 1024 * 1024)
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
