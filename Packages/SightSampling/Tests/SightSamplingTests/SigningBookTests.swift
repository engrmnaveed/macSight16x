// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightSampling
import Testing

/// The signing queue's book: what it plans to check, what it keeps, and what it drops.
struct SigningBookTests {
    static let unlimited = SigningBudget(rest: .max, holders: 0, total: .max)

    static func request(_ pid: Int32, _ program: String = "example-tool", _ priority: SigningPriority = .rest)
        -> SigningRequest
    {
        SigningRequest(
            key: Fixture.key(pid),
            path: ObservedString("/opt/example/bin/\(program)"),
            priority: priority
        )
    }

    static func reading(_ request: SigningRequest) -> SignatureReading {
        SignatureReading(identity: Fixture.signing("tool"), path: request.path)
    }

    @Test func `a process whose signature is known for its program is not checked again`() {
        var book = SigningBook()
        let tool = Self.request(10)
        #expect(book.plan([tool], budget: Self.unlimited).checks == [tool])
        book.record(tool, .success(Self.reading(tool)))
        #expect(book.plan([tool], budget: Self.unlimited).checks.isEmpty)
        #expect(book.signatures[tool.key] == Self.reading(tool))
    }

    @Test func `a process whose program changed loses its signature and is checked again`() {
        var book = SigningBook()
        let before = Self.request(10)
        book.record(before, .success(Self.reading(before)))
        let after = Self.request(10, "example-other")
        #expect(book.plan([after], budget: Self.unlimited).checks == [after])
        #expect(book.signatures[before.key] == nil)
    }

    @Test func `a refused check is not tried again for the same program, and is once the program changes`() {
        var book = SigningBook()
        let tool = Self.request(10)
        book.record(tool, .failure(.refused))
        #expect(book.plan([tool], budget: Self.unlimited).checks.isEmpty)
        #expect(book.unreadable[tool.key]?.path == tool.path)
        let other = Self.request(10, "example-other")
        #expect(book.plan([other], budget: Self.unlimited).checks == [other])
        #expect(book.unreadable[tool.key] == nil)
    }

    @Test func `a refused or unsupported check is tried again at the twelfth plan after the one that made it`() {
        for failure in [ReadFailure.refused, .notSupported] {
            var book = SigningBook()
            let tool = Self.request(10)
            #expect(book.plan([tool], budget: Self.unlimited).checks == [tool])
            book.record(tool, .failure(failure))
            for _ in 1 ..< SigningBook.retryAfter {
                #expect(book.plan([tool], budget: Self.unlimited).checks.isEmpty)
            }
            #expect(book.plan([tool], budget: Self.unlimited).checks == [tool])
            #expect(book.unreadable[tool.key] == nil)
        }
        #expect(SigningBook.retryAfter == 12)
    }

    @Test func `a process found gone, or changed while it was read, is asked again`() {
        var book = SigningBook()
        let tool = Self.request(10)
        book.record(tool, .failure(.gone))
        #expect(book.plan([tool], budget: Self.unlimited).checks == [tool])
    }

    @Test func `checks go most urgent first, in the order listed among equals`() {
        var book = SigningBook()
        let requests = [
            Self.request(1, "a", .rest), Self.request(2, "b", .ancestorOfHolder), Self.request(3, "c", .focus),
            Self.request(4, "d", .holdsSocket), Self.request(5, "e", .focus), Self.request(6, "f", .rest),
        ]
        let plan = book.plan(requests, budget: Self.unlimited)
        #expect(plan.checks.map(\.key.pid) == [3, 5, 4, 2, 1, 6])
        #expect(plan.deferred == 0)
    }

    @Test func `the budget cuts the rest first, then everything past the total, and counts what waits`() {
        var book = SigningBook()
        let requests = (1 ... 6).map { Self.request($0, "p\($0)", .rest) } + [Self.request(9, "f", .focus)]
        let plan = book.plan(requests, budget: SigningBudget(rest: 2, holders: 0, total: 10))
        #expect(plan.checks.map(\.key.pid) == [9, 1, 2])
        #expect(plan.deferred == 4)
        let urgent = (1 ... 6).map { Self.request($0, "p\($0)", .focus) }
        let capped = book.plan(urgent, budget: SigningBudget(rest: 2, holders: 0, total: 4))
        #expect(capped.checks.map(\.key.pid) == [1, 2, 3, 4])
        #expect(capped.deferred == 2)
    }

    @Test func `the proposed budget keeps the same share of a core at each interval`() {
        #expect(SigningBudget.proposed(for: .seconds(5)) == SigningBudget(rest: 5, holders: 10, total: 20))
        #expect(SigningBudget.proposed(for: .seconds(1)) == SigningBudget(rest: 1, holders: 2, total: 4))
        #expect(SigningBudget.proposed(for: .milliseconds(10)) == SigningBudget(rest: 1, holders: 2, total: 4))
        #expect(SigningBudget(rest: -1, holders: 9, total: 4) == SigningBudget(rest: 0, holders: 4, total: 4))
    }

    @Test func `a flood of focus processes leaves the holders of sockets and their ancestors their share`() {
        var book = SigningBook()
        let budget = SigningBudget(rest: 1, holders: 2, total: 4)
        let focus = (1 ... 10).map { Self.request($0, "f\($0)", .focus) }
        let holders = [Self.request(20, "h", .holdsSocket), Self.request(21, "a", .ancestorOfHolder)]
        let rest = [Self.request(30, "r", .rest)]
        let plan = book.plan(rest + holders + focus, budget: budget)
        #expect(plan.checks.map(\.key.pid) == [1, 2, 20, 21])
        #expect(plan.deferred == 9)
        // The share is kept only for holders that want a check: one holder leaves three to the focus.
        #expect(book.plan(focus + [holders[0]], budget: budget).checks.map(\.key.pid) == [1, 2, 3, 20])
        // With no holder wanting one, the focus takes the whole total, and holders never take more than it.
        #expect(book.plan(focus, budget: budget).checks.map(\.key.pid) == [1, 2, 3, 4])
        let many = (40 ... 49).map { Self.request($0, "s\($0)", .holdsSocket) }
        #expect(book.plan(many + focus, budget: budget).checks.map(\.key.pid) == [1, 2, 40, 41])
    }

    @Test func `forgetting a process drops its signature and its failure`() {
        var book = SigningBook()
        let tool = Self.request(10)
        let other = Self.request(11)
        book.record(tool, .success(Self.reading(tool)))
        book.record(other, .failure(.notSupported))
        book.forget([tool.key, other.key])
        #expect(book.signatures.isEmpty)
        #expect(book.unreadable.isEmpty)
    }
}

/// Which processes of a look want their signature checked, and how urgently.
struct SigningOrderTests {
    @Test func `focus and descendants, then holders, then their ancestors, then the rest`() {
        let shell = Fixture.key(10)
        let agent = Fixture.key(11, started: 2)
        let tool = Fixture.key(12, started: 3)
        let browser = Fixture.key(20)
        let helper = Fixture.key(21, started: 2)
        let idle = Fixture.key(30)
        let processes = [
            Fixture.facts(Fixture.launchd, parent: nil, owner: Fixture.other),
            Fixture.facts(shell), Fixture.facts(agent, parent: shell), Fixture.facts(tool, parent: agent),
            Fixture.facts(browser), Fixture.facts(helper, parent: browser), Fixture.facts(idle),
        ]
        let requests = SigningOrder.requests(for: processes, focus: [agent], socketHolders: [helper, tool])
        let priorities = Dictionary(uniqueKeysWithValues: requests.map { ($0.key, $0.priority) })
        #expect(priorities[agent] == .focus)
        #expect(priorities[tool] == .focus)
        #expect(priorities[helper] == .holdsSocket)
        #expect(priorities[browser] == .ancestorOfHolder)
        #expect(priorities[shell] == .ancestorOfHolder)
        #expect(priorities[Fixture.launchd] == .ancestorOfHolder)
        #expect(priorities[idle] == .rest)
        #expect(requests.map(\.key) == processes.map(\.key))
        #expect(requests.allSatisfy { .known($0.path) == Fixture.path("example-tool") })
    }

    @Test func `a process whose path is not known gets no request, and a loop in the parents ends`() {
        let first = Fixture.key(10)
        let second = Fixture.key(11)
        var unknown = Fixture.facts(Fixture.key(12), parent: first)
        unknown.executablePath = .unknown(.notReported)
        let requests = SigningOrder.requests(
            for: [Fixture.facts(first, parent: second), Fixture.facts(second, parent: first), unknown],
            focus: [Fixture.key(99)],
            socketHolders: [first]
        )
        #expect(requests.map(\.key) == [first, second])
        #expect(requests.map(\.priority) == [.holdsSocket, .ancestorOfHolder])
    }
}
