// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy

/// Each fact of a burst, worked out again from the records of the connections in it.
extension ReferenceGrouper {
    /// Every burst, closed or not, in the order they opened.
    var all: [Burst] {
        items.map(burst)
    }

    /// The bursts not closed: open, or sealed with a connection still open.
    var live: [Burst] {
        items.filter { $0.seal == nil || !openMembers($0).isEmpty }.map(burst)
    }

    func burst(_ item: Item) -> Burst {
        let placing = item.members.compactMap { item.placed[$0] }
        let earliest = earliest(item)
        let newest = newest(item)
        return Burst(
            id: BurstID(serial: item.serial),
            subject: subject(item),
            destination: item.destination,
            line: line(item),
            connections: item.members.count,
            untracked: 0,
            bytes: bytes(item),
            acrossGap: item.members.count { acrossGap.contains($0) },
            firstSighting: Burst.Sighting(
                time: earliest?.time ?? item.activity,
                isStart: earliest?.isStart ?? false
            ),
            newestSighting: Burst.Sighting(
                time: newest?.time ?? item.activity,
                isStart: newest?.isStart ?? false
            ),
            lastActivity: item.activity,
            lastKnownOpen: item.lastOpen,
            openConnections: openMembers(item).count,
            talking: talking(item),
            firstContact: Burst.FirstContacts(
                forActor: Self.anyYes(placing.map(\.firstContact.forActor)),
                forMac: Self.anyYes(placing.map(\.firstContact.forMac))
            ),
            notKnownOutbound: item.members.count { notOutbound.contains($0) },
            tools: tools(item),
            hosts: hosts(item),
            seal: item.seal,
            decisions: decisions(item),
            remote: item.remote
        )
    }

    /// What the policy decided for each connection in the burst, by its latest record: nothing for another account's.
    func decisions(_ item: Item) -> Burst.Decisions {
        let records = item.members.compactMap { latestRecords[$0] }
        func count(_ verdicts: Set<Verdict?>, inScope: Bool? = nil) -> Int {
            records.count { record in
                let verdict = item.account == .person ? record.verdict : nil
                return verdicts.contains(verdict) && inScope.map { $0 == (record.reason == .inScope) } != false
            }
        }
        return Burst.Decisions(
            passedInScope: count([.pass], inScope: true),
            passedOtherwise: count([.pass], inScope: false),
            noted: count([.note]),
            held: count([.hold]),
            stopped: count([.stop]),
            notDecided: count([nil])
        )
    }

    /// The key's actor, session and account, named as the first record with the weakest rule named it, with the lowest
    /// strength and the weakest root fact of every record that came into the burst.
    func subject(_ item: Item) -> Subject {
        func rule(_ subject: Subject) -> Int {
            subject.basis.rule.map { MatchRule.allCases.count - (MatchRule.allCases.firstIndex(of: $0) ?? 0) } ?? 0
        }
        func root(_ running: Observed<Bool>) -> Int {
            [.known(false), .unknown(.notCovered), .unknown(.notReported), .known(true)].firstIndex(of: running) ?? 0
        }
        let subjects = item.subjects
        guard let weakestRule = subjects.map(rule).min(),
              let named = subjects.first(where: { rule($0) == weakestRule }),
              let strength = subjects.map(\.basis.strength).min()
        else {
            preconditionFailure("a burst with no record")
        }
        let roots = subjects.compactMap(\.basis.sessionRootRunning)
        return named.with(strength: strength, sessionRootRunning: roots.min { root($0) < root($1) })
    }

    func line(_ item: Item) -> Burst.Line {
        guard item.isHeld, let hold = item.hold else {
            return Self.kind(item.line) == "stopped" ? .stopped(reason: item.stopReason) : .flowing
        }
        let amounts = item.members.map { lastHolds[$0]?.attempted }
        let attempted: Observed<UInt64>
        if let reason = Self.reason(amounts.compactMap { $0?.unknownReason }) {
            attempted = .unknown(reason)
        } else if item.members.isEmpty {
            attempted = .unknown(.notReported)
        } else {
            let total = amounts.reduce(UInt128(0)) { sum, amount in
                if case let .known(value) = amount {
                    sum + UInt128(value)
                } else {
                    sum
                }
            }
            attempted = .known(UInt64(clamping: total))
        }
        return .held(Burst.Hold(id: hold.id, outcome: hold.outcome, attempted: attempted, gapInside: item.gapInside))
    }

    func bytes(_ item: Item) -> Observed<ByteCounts> {
        let counts = item.members.compactMap { latestRecords[$0]?.bytes }
        if let reason = Self.reason(counts.compactMap(\.unknownReason)) {
            return .unknown(reason)
        }
        guard !item.members.isEmpty, openMembers(item).isEmpty else { return .unknown(.notReported) }
        var sent = UInt128(0)
        var received = UInt128(0)
        for case let .known(value) in counts {
            sent += UInt128(value.sent)
            received += UInt128(value.received)
        }
        return .known(ByteCounts(sent: UInt64(clamping: sent), received: UInt64(clamping: received)))
    }

    func talking(_ item: Item) -> Burst.Talking? {
        var latest: Date?
        for id in openMembers(item) {
            guard let record = latestRecords[id] else { continue }
            if let gap = latestGap, record.lastSeen <= gap.from {
                continue
            }
            guard let interval = record.interval else { return .whileOpen }
            let until = record.lastSeen.adding(interval).adding(configuration.talkingAllowance)
            latest = max(latest ?? until, until)
        }
        return latest.map { .through($0) }
    }

    /// The tools of the records that placed connections, the first few to come named, those of the connections in it
    /// now counted.
    func tools(_ item: Item) -> Burst.Tools {
        func key(_ tool: ConnectionActivity.Tool) -> [UInt8]? {
            if case let .named(name) = tool {
                Array(name.untrusted.utf8) + [name.isTruncated ? 1 : 0]
            } else {
                nil
            }
        }
        var kept: [([UInt8], ObservedString)] = []
        for joining in item.joinings {
            guard case let .named(name) = joining.record.tool, let key = key(joining.record.tool) else { continue }
            if !kept.contains(where: { $0.0 == key }), kept.count < configuration.tools {
                kept.append((key, name))
            }
        }
        let tools = item.members.compactMap { item.placed[$0]?.record.tool }
        let keys = tools.compactMap(key)
        return Burst.Tools(
            named: kept.filter { entry in keys.contains(entry.0) }.map(\.1),
            namedLeftOut: keys.count { key in !kept.contains { $0.0 == key } },
            subjectItself: tools.count { $0 == .subjectItself },
            notKnown: tools.count {
                if case .notKnown = $0 {
                    true
                } else {
                    false
                }
            }
        )
    }

    func hosts(_ item: Item) -> Burst.Hosts {
        var kept: [HostName] = []
        for joining in item.joinings {
            guard let host = joining.record.destination.naming.boundHost else { continue }
            if !kept.contains(host), kept.count < configuration.hosts {
                kept.append(host)
            }
        }
        let hosts = item.members.map { item.placed[$0]?.record.destination.naming.boundHost }
        return Burst.Hosts(
            named: kept.filter { hosts.contains($0) },
            leftOut: hosts.count { host in host.map { !kept.contains($0) } ?? false },
            notNamed: hosts.count { $0 == nil }
        )
    }

    static func anyYes(_ facts: [Observed<Bool>]) -> Observed<Bool> {
        if facts.contains(.known(true)) {
            return .known(true)
        }
        if let reason = reason(facts.compactMap(\.unknownReason)) {
            return .unknown(reason)
        }
        return .known(false)
    }

    static func reason(_ reasons: [UnknownReason]) -> UnknownReason? {
        reasons.contains(.notCovered) ? .notCovered : reasons.first
    }
}
