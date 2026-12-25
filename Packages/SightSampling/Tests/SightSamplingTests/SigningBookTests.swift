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
            // The failure is kept, so a second one backs off further; only a signature clears it.
            #expect(book.unreadable[tool.key]?.failures == 1)
            book.record(tool, .success(Self.reading(tool)))
            #expect(book.unreadable[tool.key] == nil)
        }
        #expect(SigningBook.retryAfter == 12)
    }

    @Test func `failures in a row back off to twelve, twenty-four, then forty-eight plans every time`() {
        var book = SigningBook()
        let tool = Self.request(10)
        var asked: [Int] = []
        for _ in 0 ..< 200 {
            let plan = book.plan([tool], budget: Self.unlimited)
            if plan.checks == [tool] {
                asked.append(book.plans)
                book.record(tool, .failure(.notSupported))
            }
        }
        #expect(asked == [1, 13, 37, 85, 133, 181])
        #expect(zip(asked.dropFirst(), asked).map { $0 - $1 } == [12, 24, 48, 48, 48])
        #expect(SigningBook.retryDelays == [12, 24, 48])
        // A program that changes starts again from the first delay.
        let other = Self.request(10, "example-other")
        #expect(book.plan([other], budget: Self.unlimited).checks == [other])
        book.record(other, .failure(.refused))
        #expect(book.unreadable[other.key]?.failures == 1)
        #expect(book.unreadable[other.key]?.retryAt == book.plans + 12)
    }

    @Test func `a retry ranks after the first checks of its priority, so failures cannot starve new processes`() {
        var book = SigningBook()
        let failing = (1 ... 24).map { Self.request($0, "f\($0)", .focus) }
        for request in failing {
            book.record(request, .failure(.notSupported))
        }
        for _ in 1 ..< SigningBook.retryAfter {
            #expect(book.plan(failing, budget: Self.unlimited).checks.isEmpty)
        }
        // Every failure is due now; the new focus processes still come first.
        let new = (30 ... 33).map { Self.request($0, "n\($0)", .focus) }
        let plan = book.plan(failing + new, budget: SigningBudget(rest: 1, holders: 2, ancestors: 1, total: 4))
        #expect(plan.checks.map(\.key.pid) == [30, 31, 32, 33])
        // A retry of a more urgent priority still comes before a first check of a less urgent one.
        let holder = Self.request(40, "h", .holdsSocket)
        let mixed = book.plan([holder] + failing, budget: Self.unlimited)
        #expect(mixed.checks.first?.key.pid == 1)
        #expect(mixed.checks.last == holder)
    }

    @Test func `a flood of holders leaves their ancestors a share the holders cannot take`() {
        var book = SigningBook()
        let budget = SigningBudget(rest: 1, holders: 2, ancestors: 1, total: 4)
        let holders = (1 ... 20).map { Self.request($0, "h\($0)", .holdsSocket) }
        let ancestors = (30 ... 34).map { Self.request($0, "a\($0)", .ancestorOfHolder) }
        let focus = (40 ... 49).map { Self.request($0, "f\($0)", .focus) }
        #expect(book.plan(holders + ancestors, budget: budget).checks.map(\.key.pid) == [1, 2, 3, 30])
        #expect(book.plan(focus + holders + ancestors, budget: budget).checks.map(\.key.pid) == [40, 41, 1, 30])
        // With no ancestor wanting one, the holders take the share; with no holder, the ancestors take all of it.
        #expect(book.plan(holders, budget: budget).checks.map(\.key.pid) == [1, 2, 3, 4])
        #expect(book.plan(focus + ancestors, budget: budget).checks.map(\.key.pid) == [40, 41, 30, 31])
        #expect(SigningBudget(rest: 1, holders: 2, ancestors: 5, total: 4).ancestors == 2)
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
        #expect(
            SigningBudget.proposed(for: .seconds(5)) == SigningBudget(rest: 5, holders: 10, ancestors: 5, total: 20)
        )
        #expect(SigningBudget.proposed(for: .seconds(1)) == SigningBudget(rest: 1, holders: 2, ancestors: 1, total: 4))
        #expect(
            SigningBudget.proposed(for: .milliseconds(10)) == SigningBudget(rest: 1, holders: 2, ancestors: 1, total: 4)
        )
        #expect(SigningBudget(rest: -1, holders: 9, total: 4) == SigningBudget(rest: 0, holders: 4, total: 4))
    }

    @Test func `the first pass has thirty checks a second, all for the rest if nobody else wants them`() {
        #expect(
            SigningBudget.firstPass(for: .seconds(1)) == SigningBudget(rest: 30, holders: 15, ancestors: 7, total: 30)
        )
        #expect(
            SigningBudget.firstPass(for: .seconds(5)) ==
                SigningBudget(rest: 150, holders: 75, ancestors: 37, total: 150)
        )
        #expect(SigningBudget.firstPass(for: .milliseconds(10)) == SigningBudget.firstPass(for: .seconds(1)))
        // The holders of sockets and their ancestors keep the shares they have in the ordinary budget.
        let holders = (100 ..< 200).map { Self.request($0, "h\($0)", .holdsSocket) }
        let ancestors = (200 ..< 300).map { Self.request($0, "a\($0)", .ancestorOfHolder) }
        let focus = (300 ..< 400).map { Self.request($0, "f\($0)", .focus) }
        var book = SigningBook()
        let checks = book.plan(holders + ancestors + focus, budget: .firstPass(for: .seconds(1))).checks
        #expect(checks.count { $0.priority == .focus } == 15)
        #expect(checks.count { $0.priority == .holdsSocket } == 8)
        #expect(checks.count { $0.priority == .ancestorOfHolder } == 7)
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
