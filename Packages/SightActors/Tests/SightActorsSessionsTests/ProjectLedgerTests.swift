// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightActorsSessions
import SightCore
import Testing

// Rule 3 (decision #60 d), the part about a project's identifier: random, assigned at first sight, and never a hash of
// the path, which would carry something derived from a private path into the policy export. The generator is passed
// in, so these tests choose what it gives.

@Suite("A project's identifier")
struct ProjectLedgerTests {
    /// A generator that hands out 1, 2, 3 and so on, and counts how often it was asked.
    final class Counter {
        private(set) var asked = 0

        func next() -> ProjectID {
            asked += 1
            return Self.project(asked)
        }

        static func project(_ number: Int) -> ProjectID {
            let raw = UUID(uuidString: "00000000-0000-4000-8000-" + String(format: "%012d", number)) ?? UUID()
            return ProjectID(rawValue: raw)
        }
    }

    @Test func `the first sight of a folder gives it what the generator gives`() throws {
        var ledger = ProjectLedger()
        let counter = Counter()
        let folder = try ProjectFixture.folder("/Users/example/dev/acme-api")

        #expect(ledger.identifier(for: folder, makeIdentifier: counter.next) == Counter.project(1))
        #expect(ledger.identifier(of: folder) == Counter.project(1))
    }

    @Test func `the same folder keeps its identifier and the generator is not asked again`() throws {
        var ledger = ProjectLedger()
        let counter = Counter()
        let folder = try ProjectFixture.folder("/Users/example/dev/acme-api")

        let first = ledger.identifier(for: folder, makeIdentifier: counter.next)
        let again = ledger.identifier(for: folder, makeIdentifier: counter.next)

        #expect(first == again)
        #expect(counter.asked == 1)
    }

    @Test func `an identifier follows the order of first sight, never the path`() throws {
        let paths = ["/Users/example/dev/acme-api", "/Users/example/dev/storefront-web", "/opt/example/infra-scripts"]
        let folders = try paths.map(ProjectFixture.folder)

        for order in [[0, 1, 2], [2, 1, 0], [1, 2, 0]] {
            var ledger = ProjectLedger()
            let counter = Counter()
            for (turn, index) in order.enumerated() {
                let given = ledger.identifier(for: folders[index], makeIdentifier: counter.next)
                #expect(given == Counter.project(turn + 1))
            }
        }
    }

    @Test func `two ledgers give the same path different identifiers when their generators differ`() throws {
        let folder = try ProjectFixture.folder("/Users/example/dev/acme-api")
        var one = ProjectLedger()
        var other = ProjectLedger()

        let first = one.identifier(for: folder) { ProjectID() }
        let second = other.identifier(for: folder) { ProjectID() }

        #expect(first != nil)
        #expect(first != second)
    }

    @Test func `folders that differ get identifiers that differ`() throws {
        var ledger = ProjectLedger()
        let counter = Counter()
        let folders = try (0 ..< 50).map { try ProjectFixture.folder("/Users/example/dev/project-\($0)") }

        let identifiers = folders.compactMap { ledger.identifier(for: $0, makeIdentifier: counter.next) }

        #expect(identifiers.count == 50)
        #expect(Set(identifiers).count == 50)
    }

    @Test func `a folder never seen has no identifier, and asking does not give it one`() throws {
        let ledger = ProjectLedger()

        #expect(try ledger.identifier(of: ProjectFixture.folder("/Users/example/dev/acme-api")) == nil)
    }

    @Test func `a generator that repeats itself never gives two folders one identifier`() throws {
        var ledger = ProjectLedger()
        let same = Counter.project(7)
        let first = try ProjectFixture.folder("/Users/example/dev/acme-api")
        let second = try ProjectFixture.folder("/Users/example/dev/storefront-web")

        #expect(ledger.identifier(for: first) { same } == same)
        #expect(ledger.identifier(for: second) { same } == nil)
        #expect(ledger.identifier(of: second) == nil)
        #expect(ledger.identifier(of: first) == same)
    }

    @Test func `a generator that repeats once is asked again`() throws {
        var ledger = ProjectLedger()
        var calls = 0
        let first = try ProjectFixture.folder("/Users/example/dev/acme-api")
        let second = try ProjectFixture.folder("/Users/example/dev/storefront-web")

        _ = ledger.identifier(for: first) { Counter.project(1) }
        let identifier = ledger.identifier(for: second) {
            calls += 1
            return calls == 1 ? Counter.project(1) : Counter.project(2)
        }

        #expect(identifier == Counter.project(2))
        #expect(calls == 2)
    }
}
