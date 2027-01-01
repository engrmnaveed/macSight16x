// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightDemo
import SightExplain
import SightNet
import Testing

/// The sample day at 10:02 rolled up by destination (`DestinationLedger`), held to the totals every screen that counts
/// the day's traffic adds up to (`DemoTrafficTotalsTests`) and to the copy guide's day.
struct DemoLedgerTests {
    typealias Total = DemoTrafficTotalsTests.Total

    let inputs: [BurstGrouper.Input]
    let day: LedgerDay

    init() throws {
        inputs = try Activity.make().inputs(through: Day.now)
        day = Self.day(of: inputs)
    }

    static func day(
        of inputs: [BurstGrouper.Input],
        scope: LedgerScope = .wholeDay,
        at moment: Date = Day.now
    ) -> LedgerDay {
        var ledger = DestinationLedger(start: Day.scenario.dayStart, scope: scope)
        ledger.apply(inputs)
        return ledger.day(at: moment)
    }

    /// The place of an entry as these tests name it: a service by its key, a host as it is.
    static func title(_ entry: LedgerEntry) -> String {
        switch entry.place.site {
        case let .service(key): key.rawValue
        case let .host(host): host.untrusted
        case .address: "An address"
        case let .thisMac(port): "This Mac:\(port)"
        case .thisMacPortNotKnown: "This Mac"
        case .browsers: "Browsers"
        case .notKept, .webView: "Not kept"
        }
    }

    /// What `DemoTrafficTotalsTests` calls a destination, where that is not the host itself.
    static let titles = [
        "Acme staging": "staging.acme-api.example", "Anthropic": "anthropic", "GitHub": "github", "Gmail": "gmail",
        "Not kept": "Browsers", "Not recognized": "files.drop.example", "npm": "npm",
        "Postgres on this Mac": "This Mac:5432", "PyPI": "pypi", "Telegram": "telegram",
        "Toolchain telemetry": "toolchain-telemetry",
    ]

    /// The number an amount gives, whole or at least, and 0 where it is not known: the held upload's alone, which its
    /// own test holds.
    static func number(_ amount: LedgerAmount) -> UInt64 {
        switch amount {
        case let .exact(bytes), let .atLeast(bytes): bytes
        case .notKnown: 0
        }
    }

    static func total(_ entries: [LedgerEntry]) -> Total {
        Total(
            entries.reduce(0) { $0 + $1.connections.number },
            sent: entries.reduce(0) { $0 + number($1.bytes.sent) },
            received: entries.reduce(0) { $0 + number($1.bytes.received) }
        )
    }

    /// Whether any of an entry's totals is given as all there was.
    static func claimsAll(_ entry: LedgerEntry) -> Bool {
        let hasExact = [entry.bytes.sent, entry.bytes.received].contains { amount in
            if case .exact = amount {
                true
            } else {
                false
            }
        }
        return entry.connections.isExact || hasExact
    }

    func entry(_ title: String) throws -> LedgerEntry {
        try #require(day.entries.first { Self.title($0) == title }, "no entry \(title)")
    }

    // MARK: The totals

    @Test func `each destination is one entry with the totals every screen adds up to`() {
        let mine = day.entries.filter { $0.account == .person }
        #expect(Set(mine.map(Self.title)).count == mine.count)
        let found = Dictionary(grouping: mine, by: Self.title).mapValues(Self.total)
        let expected = Dictionary(uniqueKeysWithValues: DemoTrafficTotalsTests.byDestination.map {
            (Self.titles[$0.key] ?? $0.key, $0.value)
        })
        #expect(found == expected)
        #expect(Self.total(mine) == DemoTrafficTotalsTests.wholeDay)
        #expect(day.rest.isEmpty)
    }

    /// Sight was not running from 3:25 to 7:41 AM, so it cannot say of any place that this was all: also of those first
    /// reached long after. The artboard writes them as whole (B9), a departure `docs/engineering/views.md` §15.1 lists.
    @Test func `every total of the day is the least there may have been`() {
        #expect(day.entries.count == 28)
        #expect(day.entries.filter { Self.claimsAll($0) }.isEmpty)
        #expect(day.entries.contains { $0.firstSeen > Day.at(7, 41) })
    }

    /// An agent's are those of all its sessions.
    @Test func `one actor's ledger has that actor's totals and no other user`() throws {
        for actor in Day.scenario.actors {
            let scope = LedgerScope.actor(actor.id, account: .person)
            let entries = Self.day(of: inputs, scope: scope).entries
            let sessions = Day.scenario.actors.filter { $0.id == actor.id }.map(DemoScenarioTests.label)
            let expected = try DemoTrafficTotalsTests.sum(sessions.map { session in
                try #require(DemoTrafficTotalsTests.byActor[session])
            })
            #expect(entries.isEmpty == (expected.connections == 0), "\(actor.name.untrusted)")
            guard !entries.isEmpty else { continue }
            #expect(Self.total(entries) == expected, "\(actor.name.untrusted)")
            #expect(entries.allSatisfy { $0.users.named.map(\.subject.id) == [actor.id] })
        }
    }

    /// The Agents session page's (B7, B8), over the same roll-up. The session began at 9:12 AM, after the time that
    /// Sight was not running, so its totals are all there was.
    @Test func `the coding agent's session has its services, whole, and nothing of any other`() throws {
        let subject = try Activity.subject(startedAs: .claudeCode)
        let scope = LedgerScope(subject, life: LedgerScope.Life(start: .began(Day.at(9, 12))))
        guard case .session = scope else {
            Issue.record("the agent's connections are of no session")
            return
        }
        let session = Self.day(of: inputs, scope: scope)
        #expect(session.entries.count == 14)
        #expect(Self.total(session.entries) == DemoTrafficTotalsTests.byActor["Claude Code in acme-api"])
        #expect(session.coverage.countsEveryConnection && session.coverage.gaps.isEmpty)
        #expect(session.entries.allSatisfy { $0.connections.isExact })
        let expected = try #require(DemoTrafficTotalsTests.byActor["Claude Code in acme-api"])
        #expect(session.bytes(of: .person) == LedgerBytes(
            sent: .exact(expected.sent),
            received: .exact(expected.received)
        ))
    }

    // MARK: What the day says of single places

    @Test func `a service has the hosts its connections were named by, and who made them`() throws {
        let github = try entry("github")
        let hosts = try #require(github.kept?.hosts)
        #expect(hosts.named.map(\.host.untrusted) == [
            "github.com", "api.github.com", "objects.githubusercontent.com",
        ])
        #expect(hosts.named.map(\.connections) == [28, 7, 3])
        let users = github.users.named.map { user in
            Day.scenario.actors.first { $0.id == user.subject.id }?.name.untrusted
        }
        #expect(users == ["Codex", "Cursor", "Claude Code"])
        #expect(github.users.named.map(\.connections) == [6, 9, 23])
    }

    /// Its one connection carried nothing, and that none before it did is more than Sight can say of the day.
    @Test func `the two places new today are new, and what the held upload's place was sent is not known`() throws {
        let new = day.entries.filter {
            if case .first = $0.kept?.firstContact.forActor {
                true
            } else {
                false
            }
        }
        #expect(new.map(Self.title) == ["toolchain-telemetry", "files.drop.example"])
        #expect(try entry("toolchain-telemetry").kept?.firstContact == LedgerFirstContact(
            forActor: .first(Day.at(9, 26, 2)), forMac: .first(Day.at(9, 26, 2)), noted: 1
        ))
        let held = try entry("files.drop.example")
        #expect(held.kept?.firstContact.forActor == .first(Day.at(9, 40, 7)))
        #expect(held.decisions.holds.map(\.outcome) == [.keptStoppedByYou])
        #expect(held.bytes == LedgerBytes(sent: .notKnown(.notReported), received: .notKnown(.notReported)))
        let others = day.entries.filter { $0 != held }
        #expect(others.allSatisfy { Self.number($0.bytes.sent) > 0 && Self.number($0.bytes.received) > 0 })
    }

    /// Decision 98: the browser's connections are one entry that says nothing of where they went.
    @Test func `where the browser connected is one entry with no place in it`() throws {
        let entry = try entry("Browsers")
        #expect(entry.destination == .ofBrowser)
        #expect(!day.entries.map(\.place.site).contains(.notKept))
        #expect(entry.kept == nil)
        #expect(entry.connections == .atLeast(8))
        #expect(entry.users.named.map(\.connections) == [8])
    }

    /// Decision 62 a: an entry of its own, by its address, with no user.
    @Test func `another account's connection is an entry of its own`() throws {
        let others = day.entries.filter { $0.account == .another }
        let entry = try #require(others.first)
        #expect(others.count == 1)
        #expect(Self.title(entry) == "An address")
        #expect(entry.users == LedgerUsers(named: [], leftOut: 1))
        #expect(entry.kept?.hosts.named.isEmpty == true)
    }

    // MARK: The day

    @Test func `the day says what was not observed`() {
        #expect(day.coverage.gaps.map(\.reason) == [.known(.notRunning)])
        #expect(day.coverage.gaps.map(\.from) == [Day.at(3, 25)])
        #expect(day.coverage.gaps.map(\.to) == [Day.at(7, 41)])
        #expect(day.coverage.looks == [LookedOnly(from: Day.at(3, 0), to: Day.at(3, 25), interval: .seconds(5))])
        #expect(day.coverage.hasSightings)
        #expect(day.coverage.existence == [.exact, .sampled])
        #expect(!day.coverage.countsEveryConnection)
        #expect(day.coverage.readThrough == .known(Day.now) && !day.coverage.isBehind)
        #expect(day.coverage.notFollowed == 0)
    }

    @Test func `the day is the same one input at a time, and in one batch the other way round`() {
        var ledger = DestinationLedger(start: Day.scenario.dayStart)
        for input in inputs {
            ledger.apply([input])
        }
        #expect(ledger.day(at: Day.now) == day)
        #expect(Self.day(of: inputs.reversed()) == day)
    }

    /// The store's roll-up is to make entries through the initializer that refuses parts that contradict each other.
    @Test func `every entry can be made again from its parts`() throws {
        for entry in day.entries {
            let made = try LedgerEntry(
                destination: entry.destination,
                account: entry.account,
                users: entry.users,
                connections: entry.connections,
                openConnections: entry.openConnections,
                bytes: entry.bytes,
                firstSeen: entry.firstSeen,
                lastActivity: entry.lastActivity,
                notKnownOutbound: entry.notKnownOutbound,
                decisions: entry.decisions,
                kept: entry.kept
            )
            #expect(made == entry)
        }
    }
}
