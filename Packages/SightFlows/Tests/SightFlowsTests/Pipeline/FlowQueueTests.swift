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
            queue.append(.change(.updated(facts), owner: nil))
        }
        queue.removeChanges(of: flows[0].id)
        #expect(queue.items.map(\.connection) == [flows[1].id])
    }

    /// The bound for clearing revisions alone, then with a separate signature for every provisional connection,
    /// including those with something still in the queue. This excludes the text they point to (store.md §15.9).
    @Test(arguments: [(1, 16_000_000), (2, 20_000_000)])
    func `an item is small enough for the queue to stay within its bound`(providers: Int, bound: Int) {
        let limits = FlowLimits()
        // A full queue, and over its limit a revision for every connection a provider may have open, every one
        // remembered and every one being written, were they all to turn out a browser's. One whose first record waits
        // is put right there and takes no more room.
        let open = providers * ProviderStream.openRecordLimit
        let most = limits.queue + open + limits.ended + limits.batch
        #expect(MemoryLayout<FlowItem>.stride * most <= bound)
        let withSignatures = limits.queue + 2 * (limits.queue + open + limits.ended) + limits.held
        #expect(MemoryLayout<FlowItem>.stride * withSignatures <= (providers == 1 ? 37_000_000 : 45_000_000))
    }
}

// MARK: - Far ends taken back

extension FlowQueueTests {
    private struct Waiting {
        let opened: FlowItem
        let updated: FlowItem
        let takenBack: FlowItem

        init(_ number: Int, keepsFarEnd: Bool = false) throws {
            let process = MadeProcess(pid: Int32(number), signedAt: nil)
            let facts = try FlowFacts(MadeFlow(number, process).record(), sighted: true) { $0 }
            let joiner = FlowJoiner(personUserID: 501, agents: .none, browsers: MadeProcess.browsers)
            let answer = process.answer(at: 0)
            let given = try joiner.attribution(of: .known(process.key), answer, .init(joinFlags: []))
            let owner = FlowOwner(given)
            opened = try .change(.opened(FlowOpening(
                run: FlowRunID(rawValue: 1), facts: facts, attribution: given, destination: facts.destination
            )), owner: owner)
            updated = .change(.updated(facts), owner: owner)
            takenBack = try .change(.revised(FlowRevision(
                connection: facts.connection,
                attribution: joiner.attribution(of: .known(process.key), answer, .init(joinFlags: .revised)),
                keepsFarEnd: keepsFarEnd
            )), owner: owner)
        }
    }

    @Test func `only a first record or revision of that process must follow its signature in another batch`() throws {
        let own = try Waiting(1, keepsFarEnd: true)
        let other = try Waiting(2, keepsFarEnd: true)
        let joiner = FlowJoiner(personUserID: 501, agents: .none, browsers: MadeProcess.browsers)
        let process = try joiner.stored(MadeProcess(pid: 1).record(at: 1))
        let word = try FlowItem.signature(FlowSignature(process: process, connection: #require(own.opened.connection)))
        for later in [own.opened, own.takenBack] {
            #expect(Self.sizes([word, own.updated, other.opened, other.takenBack, later]) == [4, 1])
        }
    }

    /// Two far ends may be taken back in a batch here. The second ends it, with all that came before it. A revision
    /// that keeps the far end counts as any other change.
    @Test func `a batch ends with the last far end it may take back`() throws {
        let back = try (1 ... 5).map { try Waiting($0).takenBack }
        let kept = try (6 ... 9).map { try Waiting($0, keepsFarEnd: true).takenBack }
        #expect(Self.sizes([
            kept[0], back[0], kept[1], back[1], back[2], back[3], kept[2], back[4], kept[3],
        ]) == [4, 2, 3])
    }

    /// For a session that nothing names the store looks through whole tables, so one is taken back in a batch.
    @Test func `a batch ends with a session that is taken back`() throws {
        let back = try (1 ... 3).map { try Waiting($0).takenBack }
        let kept = try (6 ... 9).map { try Waiting($0, keepsFarEnd: true).takenBack }
        let others = (20 ... 22).map { FlowItem.sessionNotKept(MadeSession.root($0)) }
        #expect(Self.sizes([
            kept[0], back[0], others[0], others[1], back[1], kept[1], back[2], kept[2], others[2], kept[3],
        ]) == [3, 1, 3, 2, 1])
    }

    /// How many of some items each batch takes, which are written in their order. Six are the most, and two far ends.
    private static func sizes(_ items: [FlowItem]) -> [Int] {
        var queue = FlowQueue(limit: 100, batch: 6, clearings: 2)
        for item in items {
            queue.append(item)
        }
        var sizes: [Int] = []
        var written: [FlowItem] = []
        while !queue.items.isEmpty {
            let batch = Array(queue.take())
            sizes.append(batch.count)
            written += batch
            queue.finishWritten()
        }
        #expect(written == items)
        return sizes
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
        #expect(queue.takeBackFarEnds() == (1, []))
        #expect(Self.farEnds(queue) == [false, true, true, false, true, true])
        #expect(queue.takeBackFarEnds() == (0, []), "it was done")
    }

    /// What an answer about the process of the made connection of that number says, which is remembered or not.
    private static func correction(
        _ number: Int,
        isAwaited: Bool,
        keepsFarEnds: Bool = false,
        isFinal: Bool = true
    ) throws -> FlowCorrection {
        let process = MadeProcess(pid: Int32(number))
        let joiner = FlowJoiner(personUserID: 501, agents: .none, browsers: MadeProcess.browsers)
        func given(_ joinFlags: JoinFlags) throws -> [JoinFlags: FlowJoined] {
            let answer = process.answer(at: 0)
            return try [.provisional: FlowJoined(
                joiner.attribution(of: .known(process.key), answer, .init(joinFlags: joinFlags))
            )]
        }
        return try FlowCorrection(
            process: process.key,
            isFinal: isFinal,
            keepsFarEnds: keepsFarEnds,
            clearsSettled: !keepsFarEnds,
            awaited: isAwaited ? [MadeFlow(number, process).id] : [],
            openings: given([]),
            revisions: given(.revised)
        )
    }

    /// Whether each first record that waits still has its provisional answer.
    private static func provisional(_ queue: FlowQueue) -> [Bool] {
        queue.items.compactMap { $0.opening?.attribution.joinFlags.contains(.provisional) }
    }

    /// Of three programs' connections the first's is put right: by its process alone, or by the new answer too where it
    /// is remembered.
    @Test func `a process's first records are put right where they wait, and no other's`() throws {
        let flows = try (1 ... 3).map { try Waiting($0) }
        for isAwaited in [false, true] {
            var queue = FlowQueue(limit: 100, batch: 3)
            for item in flows.map(\.opened) + flows.map(\.updated) {
                queue.append(item)
            }
            var corrected = try queue.putRight(Self.correction(1, isAwaited: isAwaited))
            #expect(Self.farEnds(queue) == [false, true, true, false, true, true])
            #expect(Self.provisional(queue) == [!isAwaited, true, true])
            #expect(corrected.takenBack == 1)
            let id = MadeFlow(1, nil).id
            #expect(corrected.settled == (isAwaited ? [] : [id]))
            let taken = [corrected.take(id), corrected.take(id)]
            #expect(taken == [isAwaited, false], "there was one")

            corrected = try queue.putRight(Self.correction(2, isAwaited: isAwaited, keepsFarEnds: true))
            #expect(Self.farEnds(queue) == [false, true, true, false, true, true])
            #expect(Self.provisional(queue) == [!isAwaited, !isAwaited, true])
            #expect(corrected.takenBack == 0)
            #expect(corrected.settled == [])
        }
    }

    /// Its process is remembered for as long as the write is under way: a write that fails gives the record back.
    @Test func `what is being written is put right once the write has failed`() throws {
        let (flow, other) = try (Waiting(1), Waiting(2))
        for isWritten in [false, true] {
            var queue = FlowQueue(limit: 100, batch: 2)
            for item in [other.opened, flow.opened, flow.updated] {
                queue.append(item)
            }
            #expect(queue.take().count == 2)
            #expect(queue.beingOpened == [MadeFlow(1, nil).id, MadeFlow(2, nil).id])
            let corrected = try queue.putRight(Self.correction(1, isAwaited: false))
            #expect(corrected.takenBack == 0)
            #expect(queue.takeBackFarEnds() == (0, []))
            #expect(Self.farEnds(queue) == [true, true, true])
            if isWritten {
                queue.finishWritten()
                #expect(Self.farEnds(queue) == [true], "it says what its row says")
                // Nor is the process remembered for longer: what it does next has an answer of its own.
                queue.append(flow.opened)
                #expect(queue.take().count == 2)
                queue.finishFailed()
                #expect(queue.takeBackFarEnds() == (0, []))
                #expect(Self.farEnds(queue) == [true, true])
            } else {
                queue.finishFailed()
                #expect(queue.takeBackFarEnds() == (0, [MadeFlow(1, nil).id]))
                #expect(Self.farEnds(queue) == [true, false, false])
            }
            #expect(queue.beingOpened.isEmpty)
        }
    }

    /// The later records of a connection say what its row says, or the store would refuse them.
    @Test func `what is being written stays, and its later records with it`() throws {
        let flow = try Waiting(1)
        var queue = FlowQueue(limit: 100, batch: 1)
        queue.append(flow.opened)
        queue.append(flow.updated)
        #expect(queue.take().count == 1)
        queue.append(flow.takenBack)
        #expect(queue.takeBackFarEnds() == (0, []))
        #expect(Self.farEnds(queue) == [true, true])
        queue.finishFailed()
        #expect(queue.takeBackFarEnds() == (1, []))
        #expect(Self.farEnds(queue) == [false, false])
        // Were it written instead, its later record would wait as it is.
        queue = FlowQueue(limit: 100, batch: 1)
        queue.append(flow.updated)
        queue.append(flow.takenBack)
        #expect(queue.takeBackFarEnds() == (0, []))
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
