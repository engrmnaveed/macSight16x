// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
@testable import SightSampling
import Testing

/// What a check waits for: the plan takes one above before the one that names it, from the share of the one that waits.
struct SigningBookLineTests {
    static func request(
        _ pid: Int32,
        _ priority: SigningPriority = .rest,
        above: Int32? = nil
    ) -> SigningRequest {
        SigningRequest(
            key: Fixture.key(pid), path: ObservedString("/opt/example/bin/tool-\(pid)"), priority: priority,
            above: above.map { Fixture.key($0) }
        )
    }

    /// The processes a new book plans to check, in order.
    static func planned(_ requests: [SigningRequest], _ budget: SigningBudget) -> [Int32] {
        var book = SigningBook()
        return book.plan(requests, budget: budget).checks.map(\.key.pid)
    }

    @Test(arguments: [
        // One for a focus process: its line from the top, and nothing of it that does not fit.
        (SigningBudget(rest: 0, holders: 0, total: 1), [1]),
        (SigningBudget(rest: 0, holders: 0, total: 2), [1, 2]),
        (SigningBudget(rest: 0, holders: 0, total: 3), [1, 2, 3]),
        // The line counts as the one that waits does: the rest's own figure is not touched by it.
        (SigningBudget(rest: 1, holders: 0, total: 9), [1, 2, 3, 4]),
        (SigningBudget(rest: 9, holders: 0, total: 9), [1, 2, 3, 4, 5]),
    ])
    func `a line is taken from the top, for the one that waits, as far as there is room`(
        budget: SigningBudget, expected: [Int32]
    ) {
        let requests = [
            Self.request(5, above: 4), Self.request(4), Self.request(3, .focus, above: 2),
            Self.request(2, above: 1), Self.request(1),
        ]
        #expect(Self.planned(requests, budget) == expected)
    }

    @Test func `a line that does not fit the rest's own figure is not taken from below`() {
        let requests = [Self.request(3, above: 2), Self.request(2, above: 1), Self.request(1), Self.request(9)]
        #expect(Self.planned(requests, SigningBudget(rest: 2, holders: 0, total: 9)) == [1, 2])
    }

    /// A line of the focus that reaches a holder of sockets uses the holders' share no more than the holder itself
    /// would: what it took of them is no longer kept back.
    @Test func `the shares are kept for those that still wait`() {
        let requests = [
            Self.request(3, .focus, above: 2), Self.request(2, .holdsSocket, above: 1),
            Self.request(1, .ancestorOfHolder), Self.request(4, .focus), Self.request(5, .focus),
            Self.request(6, .holdsSocket),
        ]
        // One of four is kept for a holder. The line has taken one of two, and the other still wants its place.
        #expect(Self.planned(requests, SigningBudget(rest: 0, holders: 1, total: 4)) == [1, 2, 3, 6])
        // With no holder left to wait, nothing is kept back.
        #expect(
            Self.planned(Array(requests.dropLast()), SigningBudget(rest: 0, holders: 1, total: 4)) == [1, 2, 3, 4]
        )
    }

    @Test func `one above that is known already, or failed and is not due, is passed`() {
        var book = SigningBook()
        let requests = [
            Self.request(4, .focus, above: 3), Self.request(3, above: 2), Self.request(2, above: 1), Self.request(1),
        ]
        book.record(requests[1], .success(SignatureReading(
            identity: Fixture.signing("tool"), path: requests[1].path
        )))
        book.record(requests[2], .failure(.notSupported))
        let plan = book.plan(requests, budget: SigningBudget(rest: 0, holders: 0, total: 9))
        #expect(plan.checks.map(\.key.pid) == [1, 4])
        #expect(plan.deferred == 0)
    }

    @Test func `one above that is not asked for holds nobody back, and a loop ends`() {
        let budget = SigningBudget(rest: 9, holders: 0, total: 9)
        #expect(Self.planned([Self.request(2, above: 1)], budget) == [2])
        let loop = [Self.request(1, above: 2), Self.request(2, above: 1), Self.request(3, above: 3)]
        #expect(Self.planned(loop, budget).sorted() == [1, 2, 3])
    }

    @Test func `each is asked for once, however many wait for it`() {
        let requests = (2 ... 9).map { Self.request($0, above: 1) } + [Self.request(1)]
        #expect(Self.planned(requests, SigningBudget(rest: 4, holders: 0, total: 9)) == [1, 2, 3, 4])
    }
}

/// Which one above a request names: the nearest whose signature the stream has not told, by who the stream said
/// started whom.
struct SigningOrderLinkTests {
    /// A process as the stream has it.
    struct Told {
        var parent: Int32?
        var isSigned = false
    }

    static func above(_ told: [Int32: Told], asked: [Int32]) -> [Int32: Int32] {
        let records = told.map { pid, told in
            let record = ObservedProcess(
                key: Fixture.key(pid), source: .sampling,
                parent: told.parent.map { .known(Fixture.key($0)) } ?? .unknown(.notReported),
                ownerUserID: .known(501), executablePath: Fixture.path("tool"), name: .unknown(.notReported),
                signing: told.isSigned ? .known(Fixture.signing("tool")) : .unknown(.notReported),
                workingDirectory: .unknown(.notReported), responsible: .unknown(.notReported),
                firstSeen: Fixture.at(0), lastSeen: Fixture.at(0), exit: nil
            )
            return (record.key, record)
        }
        let byKey = Dictionary(uniqueKeysWithValues: records)
        let requests = asked.map { SigningBookLineTests.request($0) }
        let linked = SigningOrder.linked(requests) { byKey[$0] }
        return linked.reduce(into: [:]) { $0[$1.key.pid] = $1.above?.pid }
    }

    @Test func `it is the nearest that is asked for and not told, past those that are neither`() {
        let told: [Int32: Told] = [
            1: Told(), 2: Told(parent: 1), 3: Told(parent: 2, isSigned: true), 4: Told(parent: 3), 5: Told(parent: 4),
        ]
        #expect(Self.above(told, asked: [5, 4, 3, 2, 1]) == [2: 1, 4: 2, 5: 4])
        // 4 has no path, or has exited: nobody asks for its signature, and 2 is above it still.
        #expect(Self.above(told, asked: [5, 3, 2, 1]) == [2: 1, 5: 2])
    }

    @Test func `one that is told already names nobody, and one the stream does not know is the end`() {
        #expect(Self.above([1: Told(), 2: Told(parent: 1, isSigned: true)], asked: [1, 2]).isEmpty)
        #expect(Self.above([2: Told(parent: 1), 3: Told(parent: 2)], asked: [2, 3]) == [3: 2])
    }

    @Test func `a loop ends`() {
        let told: [Int32: Told] = [1: Told(parent: 2), 2: Told(parent: 1), 3: Told(parent: 3)]
        #expect(Self.above(told, asked: [1, 2, 3])[3] == nil)
    }

    @Test func `the siblings of a long chain name the same one`() {
        var told: [Int32: Told] = [1: Told()]
        for pid in Int32(2) ... 500 {
            told[pid] = Told(parent: pid - 1, isSigned: true)
        }
        for pid in Int32(501) ... 520 {
            told[pid] = Told(parent: 500)
        }
        let above = Self.above(told, asked: told.keys.sorted().reversed())
        #expect(above.count == 20)
        #expect(Set(above.values) == [1])
    }
}
