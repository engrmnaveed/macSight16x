// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightExplain

extension DestinationLedgerPropertyTests {
    /// Where two days first differ, by fact, with nothing observed in the message.
    static func difference(_ mine: LedgerDay, _ theirs: LedgerDay) -> String? {
        guard mine != theirs else { return nil }
        guard mine.coverage == theirs.coverage else { return "the day's coverage" }
        guard mine.entries.count == theirs.entries.count else {
            return "\(mine.entries.count) entries for \(theirs.entries.count)"
        }
        for (number, (one, two)) in zip(mine.entries, theirs.entries).enumerated() where one != two {
            let facts: [(String, Bool)] = [
                ("place", one.place == two.place), ("destination", one.destination == two.destination),
                ("users", one.users == two.users), ("connections", one.connections == two.connections),
                ("open", one.openConnections == two.openConnections),
                ("sent \(one.bytes.sent) for \(two.bytes.sent)", one.bytes.sent == two.bytes.sent),
                ("received \(one.bytes.received) for \(two.bytes.received)", one.bytes.received == two.bytes.received),
                ("first seen", one.firstSeen == two.firstSeen), ("last activity", one.lastActivity == two.lastActivity),
                ("direction", one.notKnownOutbound == two.notKnownOutbound),
                ("decisions", one.decisions == two.decisions), ("hosts", one.kept?.hosts == two.kept?.hosts),
                ("first contact", one.kept?.firstContact == two.kept?.firstContact),
            ]
            return "entry \(number): \(facts.filter { !$0.1 }.map(\.0).joined(separator: ", "))"
        }
        return mine.rest == theirs.rest ? "the start or the scope" : "the places past the most listed"
    }

    /// What the days reached, to show that the test exercises each rule.
    struct Reached: CustomStringConvertible {
        /// The things of a day's rest are listed here, since a day with no rest says nothing of them.
        private var counts = [
            "places left out": 0, "another account's places left out": 0, "places left out not all told apart": 0,
            "a noted first contact left out": 0, "an open connection left out": 0, "all places left out counted": 0,
        ]

        /// Counts the connections last seen before the day and only found gone in it, which no entry can show.
        mutating func note(_ inputs: [BurstGrouper.Input], start: Date) {
            counts["found gone in the day alone", default: 0] += inputs.count { input in
                guard case let .connection(record) = input, let end = record.end else { return false }
                return !end.isExact && end.time >= start && record.lastSeen < start
            }
        }

        /// Every thing worth reaching, and whether an entry reached it.
        private static func things(_ entry: LedgerEntry) -> [(String, Bool)] {
            let contact = entry.kept?.firstContact
            let hosts = entry.kept?.hosts
            return [
                ("exact", entry.bytes.sent.isExact), ("at least", entry.bytes.sent.isAtLeast),
                ("not known", !entry.bytes.sent.isExact && !entry.bytes.sent.isAtLeast),
                ("too large", entry.bytes.total == .atLeast(.max)),
                ("every connection", entry.connections.isExact), ("connections at least", !entry.connections.isExact),
                (
                    "an amount short on its own",
                    entry.connections.isExact && (entry.bytes.sent.isAtLeast || entry.bytes.received.isAtLeast)
                ),
                ("not kept", entry.place.site == .notKept && entry.account == .person),
                ("a browser's", entry.place.site == .browsers), ("another account", entry.account == .another),
                ("another account's not kept", entry.place.site == .notKept && entry.account == .another),
                ("several users", entry.users.named.count > 1), ("users left out", entry.users.leftOut > 0),
                ("several hosts", (hosts?.named.count ?? 0) > 1), ("hosts left out", (hosts?.leftOut ?? 0) > 0),
                ("addresses left out", hosts?.named.contains { $0.endpoints.leftOut > 0 } == true),
                ("open", entry.openConnections > 0), ("holds", !entry.decisions.holds.isEmpty),
                ("a noted first contact", (contact?.noted ?? 0) > 0),
                (
                    "an actor's first contact after the entry's",
                    contact?.forActor.isFirst(after: entry.firstSeen) == true
                ),
                ("a first contact not known", contact?.forActor == .notKnown(.notCovered)),
                (
                    "this Mac's first contact alone",
                    contact?.forActor.isFirst(after: .distantPast) == false
                        && contact?.forMac.isFirst(after: .distantPast) == true
                ),
                ("an unknown direction", entry.notKnownOutbound > 0),
            ]
        }

        mutating func note(_ day: LedgerDay, limits: DestinationLedger.Limits) {
            for entry in day.entries {
                for (thing, isReached) in Self.things(entry) {
                    counts[thing, default: 0] += isReached ? 1 : 0
                }
            }
            for rest in day.rest {
                let isAnothers = rest.account == .another
                counts[isAnothers ? "another account's places left out" : "places left out", default: 0] += 1
                let isMore = rest.connections.isExact && rest.places == .atLeast(limits.countedPlaces)
                counts["places left out not all told apart", default: 0] += isMore ? 1 : 0
                counts["all places left out counted", default: 0] += rest.places.isExact ? 1 : 0
                counts["a noted first contact left out", default: 0] += rest.noted > 0 ? 1 : 0
                counts["an open connection left out", default: 0] += rest.openConnections > 0 ? 1 : 0
            }
            counts["gaps", default: 0] += day.coverage.gaps.count
            counts["gaps left out", default: 0] += day.coverage.gapsLeftOut
            counts["looks that were over", default: 0] += day.coverage.looks.count { $0.to != nil }
            counts["looks that go on", default: 0] += day.coverage.looks.count { $0.to == nil }
            counts["looks left out", default: 0] += day.coverage.looksLeftOut
            counts["looks proven alone", default: 0] += day.coverage.hasSightings && day.coverage.looks.isEmpty ? 1 : 0
            counts["read up to the moment", default: 0] += day.coverage.isBehind ? 0 : 1
            counts["read less far", default: 0] += day.coverage.isBehind ? 1 : 0
            counts["open when the day began", default: 0] += day.entries.count { $0.firstSeen == day.start }
            counts["one subject", default: 0] += day.scope != .wholeDay && !day.entries.isEmpty ? 1 : 0
            guard case .session = day.scope, !day.entries.isEmpty else { return }
            counts["a session seen from its start", default: 0] += day.coverage.time.startWasSeen ? 1 : 0
            counts["a session already running", default: 0] += day.coverage.time.startWasSeen ? 0 : 1
            counts["a session with no gap", default: 0] += day.coverage.gaps.isEmpty ? 1 : 0
            counts["a session with a gap", default: 0] += day.coverage.gaps.isEmpty ? 0 : 1
        }

        /// What no day reached.
        var missing: [String] {
            counts.filter { $0.value == 0 }.map(\.key).sorted()
        }

        var description: String {
            counts.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")
        }
    }
}

private extension LedgerAmount {
    var isExact: Bool {
        if case .exact = self {
            true
        } else {
            false
        }
    }

    var isAtLeast: Bool {
        if case .atLeast = self {
            true
        } else {
            false
        }
    }
}

private extension LedgerContact {
    func isFirst(after time: Date) -> Bool {
        if case let .first(first) = self {
            first > time
        } else {
            false
        }
    }
}
