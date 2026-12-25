// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightSampling
import Testing

/// A family of made-up processes that ran before Sight started: who started whom, and what each runs. A process comes
/// after the one that started it.
struct Family: Sendable, CustomTestStringConvertible {
    let name: String
    /// The program of each, and the place of the one that started it; none for one that `launchd` started.
    let members: [(program: String, under: Int?)]

    var testDescription: String {
        name
    }

    /// A terminal, its shell, an agent, and through a shell of its own the same agent again with a tool: each started
    /// the next.
    static let line = Family(name: "a line", members: [
        ("terminal", nil), ("shell", 0), ("agent", 1), ("shell", 2), ("agent", 3), ("tool", 4),
    ])
    /// The same agent twice below the first, once by itself and once through a shell, which has a tool.
    static let branches = Family(name: "branches", members: [
        ("terminal", nil), ("agent", 0), ("agent", 1), ("shell", 1), ("agent", 3), ("tool", 3),
    ])

    var keys: [ProcessKey] {
        members.indices.map { Fixture.key(Int32(100 + $0), started: Int64(1 + $0)) }
    }

    /// What a look reads of each.
    var facts: [ProcessFacts] {
        let keys = keys
        return members.indices.map { index in
            Fixture.facts(
                keys[index], parent: members[index].under.map { keys[$0] } ?? Fixture.launchd,
                program: members[index].program
            )
        }
    }

    /// Every one above the one at `index`, the nearest first.
    func above(_ index: Int) -> [Int] {
        Array(sequence(state: index) { current in
            guard let next = members[current].under else { return nil }
            current = next
            return next
        })
    }

    /// Every order of `count` things.
    static func orders(of count: Int) -> [[Int]] {
        func orders(_ items: [Int]) -> [[Int]] {
            guard items.count > 1 else { return [items] }
            return items.indices.flatMap { index -> [[Int]] in
                var rest = items
                let first = rest.remove(at: index)
                return orders(rest).map { [first] + $0 }
            }
        }
        return orders(Array(0 ..< count))
    }
}

/// A made-up Mac on which one family runs, looked at once a second, as the provider looks: each look passes in what the
/// checks found and the checks it plans run before the next. One reader takes every event as it comes.
struct FamilyMac {
    let family: Family
    var driver = CoreDriver()
    var book = SigningBook()
    var reader: ProcessSubscriber
    /// What runs now, in the order a look lists it.
    var processes: [ProcessFacts]
    /// Those that hold a socket.
    var holders: Set<ProcessKey> = []
    /// The budget the checks are cut to, or `nil` for the one the core gives.
    var budget: SigningBudget?
    /// Those whose next checks fail, and how many.
    var failing: [ProcessKey: Int] = [:]
    /// Those that a look cannot read: it says only that something runs under the pid.
    var unreadable: Set<ProcessKey> = []
    private(set) var looks = 0

    /// One check a look, whoever wants it.
    static let oneCheck = SigningBudget(rest: 1, holders: 0, total: 1)

    /// The family, listed in this order.
    init(_ family: Family, listed order: [Int]? = nil, holders: Set<Int> = [], budget: SigningBudget? = oneCheck) {
        self.family = family
        let facts = family.facts
        processes = (order ?? Array(facts.indices)).map { facts[$0] }
        self.holders = Set(holders.map { facts[$0].key })
        self.budget = budget
        reader = ProcessSubscriber(1, in: &driver)
        driver.core.setProcessAttention(Attention(isWatched: true, focus: []), at: .zero)
    }

    /// The signature of the program a process runs.
    static func signature(of path: ObservedString) -> SigningIdentity {
        let name = path.untrusted.split(separator: "/").last.map(String.init) ?? ""
        return Fixture.signing(name)
    }

    /// The next look when it is due, then the checks it planned. Returns what the reader was told.
    @discardableResult
    mutating func look() -> [ProcessEvent] {
        guard let due = driver.core.nextDue() else { return [] }
        let sockets = Dictionary(uniqueKeysWithValues: holders.map { key in
            (key, SocketsReading.complete([Fixture.connected(UInt64(key.pid), local: UInt16(50000 + key.pid))]))
        })
        let list = processes.map { facts in
            ProcessReading(
                pid: facts.key.pid,
                facts: unreadable.contains(facts.key) ? .failure(.refused) : .success(facts)
            )
        }
        let completion = driver.look(
            at: due / .seconds(1), .success(ProcessList(processes: list, isComplete: true)),
            of: processes.filter { !unreadable.contains($0.key) }, sockets: sockets, signing: SigningResults(book)
        )
        looks += 1
        guard let completion else { return [] }
        book.forget(completion.released)
        check(completion)
        return reader.take(from: &driver)
    }

    /// The process exits, and `launchd` takes on those it started.
    mutating func exit(_ key: ProcessKey) {
        processes.removeAll { $0.key == key }
        for index in processes.indices where processes[index].parent == .known(key) {
            processes[index].parent = .known(Fixture.launchd)
        }
    }

    /// Runs the checks a look planned, one after another.
    private mutating func check(_ completion: LookCompletion) {
        for request in book.plan(completion.signingRequests, budget: budget ?? completion.signingBudget).checks {
            if let left = failing[request.key], left > 0 {
                failing[request.key] = left - 1
                book.record(request, .failure(.notSupported))
            } else {
                book.record(request, .success(SignatureReading(
                    identity: Self.signature(of: request.path), path: request.path
                )))
            }
        }
    }

    /// The processes the one at `index` rests on, so far not told of with a signature.
    func untoldAbove(_ key: ProcessKey) -> [ProcessKey] {
        let keys = family.keys
        guard let index = keys.firstIndex(of: key) else { return [] }
        return family.above(index).map { keys[$0] }.filter { above in
            driver.core.state.runningProcesses.contains { $0.key == above && !$0.signing.isKnown }
        }
    }
}
