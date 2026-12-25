// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy

/// The rules of the reference, each written as plainly as it can be.
extension ReferenceGrouper {
    static func line(_ record: ConnectionActivity) -> String {
        if record.subject.account == .another {
            return "flowing"
        }
        if let hold = record.hold {
            return "held \(hold.id.rawValue)"
        }
        if record.verdict == .stop {
            return "stopped \(record.reason.map { "\($0.rawValue)" } ?? "-")"
        }
        return "flowing"
    }

    /// Until when a record knows its connection to have been open: an end counts only where it was seen.
    static func lastOpen(_ record: ConnectionActivity) -> Date {
        guard let end = record.end, end.isExact, end.time > record.lastSeen else { return record.lastSeen }
        return end.time
    }

    static func kind(_ line: String) -> Substring {
        line.prefix { $0 != " " }
    }

    static func moves(from current: String, to next: String) -> Bool {
        switch (kind(current), kind(next)) {
        case ("flowing", "held"), ("flowing", "stopped"), ("stopped", "held"): true
        case ("held", "held"): current != next
        default: false
        }
    }

    /// The destination key, written as text made of identifiers.
    static func place(_ record: ConnectionActivity) -> String {
        switch record.destination.naming {
        case let .service(key, _, _): "service \(key.rawValue)"
        case let .host(bound): "host \(bound.host.untrustedBytes)"
        case let .address(address, reason): "address \(address.ipv4MappedAsIPv4.octets) \(reason)"
        case let .thisMac(_, port): "this Mac \(port)"
        case .notKept: "not kept"
        }
    }

    static func isEarlier(_ one: Joining, _ two: Joining) -> Bool {
        one.time < two.time || (one.time == two.time && one.record.id.rawValue < two.record.id.rawValue)
    }

    /// When the first connection was placed in it.
    func earliest(_ item: Item) -> Joining? {
        item.joinings.min(by: Self.isEarlier)
    }

    /// When the latest connection was placed in it.
    func newest(_ item: Item) -> Joining? {
        item.joinings.max(by: Self.isEarlier)
    }

    func openMembers(_ item: Item) -> [ConnectionID] {
        item.members.filter { latestRecords[$0]?.end == nil }
    }

    func spanDeadline(_ item: Item) -> Date {
        (earliest(item)?.time ?? item.activity).adding(configuration.span)
    }

    func quietDeadline(_ item: Item) -> Date {
        item.quietFrom.adding(configuration.quiet)
    }

    func dueSeal(_ item: Item) -> Burst.Seal {
        let span = spanDeadline(item)
        let quiet = quietDeadline(item)
        if openMembers(item).isEmpty, item.isHeld || quiet < span {
            return Burst.Seal(reason: .quiet, time: quiet)
        }
        return Burst.Seal(reason: .span, time: span)
    }

    /// Seals what is due with the stream at `limit`: a span before it, or at it once read through it; a quiet before
    /// it. A held line has no span.
    mutating func sweep(_ limit: Date, readThrough: Bool) {
        for index in items.indices where items[index].seal == nil {
            let item = items[index]
            let span = spanDeadline(item)
            let spanDue = !item.isHeld && (readThrough ? span <= limit : span < limit)
            let quietDue = openMembers(item).isEmpty && quietDeadline(item) < limit
            if spanDue || quietDue {
                items[index].seal = dueSeal(item)
            }
        }
    }

    /// The burst a connection placed at `time` goes into, sealing or opening bursts as the rules say.
    mutating func place(at time: Date, _ record: ConnectionActivity, line: String, reason: ReasonCode?) -> Int {
        let place = Self.place(record)
        let held = Self.kind(line) == "held"
        func make(_ seal: Burst.Seal?) -> Int {
            self.make(record, line: line, reason: reason, seal: seal)
        }
        if !held, let gap = latestGap, time <= gap.from {
            return make(Burst.Seal(reason: .gap(gap.reason), time: gap.from))
        }
        if let index = items.firstIndex(where: {
            $0.seal == nil && $0.isOf(record.subject) && $0.place == place && $0.line == line
        }) {
            let item = items[index]
            let withinSpan = held || time < spanDeadline(item)
            let withinQuiet = !openMembers(item).isEmpty || time <= quietDeadline(item)
            let earliest = earliest(item)?.time ?? item.activity
            let newest = newest(item)?.time ?? item.activity
            if !(withinSpan && withinQuiet) {
                items[index].seal = dueSeal(item)
            } else if !held, time < earliest, newest >= time.adding(configuration.span) {
                alone += 1
                return make(Burst.Seal(reason: .span, time: time.adding(configuration.span)))
            } else {
                return index
            }
        }
        makeRoom(record.subject, kind: Self.kind(line), time: frontier ?? time)
        return make(nil)
    }

    /// A new burst with the line given, its hold's facts the latest the connection's records gave.
    mutating func make(_ record: ConnectionActivity, line: String, reason: ReasonCode?, seal: Burst.Seal?) -> Int {
        let activity = Self.moment(.connection(record)) ?? record.lastSeen
        items.append(Item(
            serial: UInt64(items.count + 1),
            actor: record.subject.id,
            session: record.subject.session,
            account: record.subject.account,
            place: Self.place(record),
            line: line,
            stopReason: reason,
            destination: record.destination,
            remote: record.remote,
            hold: Self.kind(line) == "held" ? lastHolds[record.id] : nil,
            activity: activity,
            lastOpen: Self.lastOpen(record),
            quietFrom: activity,
            seal: seal
        ))
        return items.count - 1
    }

    /// A burst a limit may seal: any open one but a held line with an open connection.
    func isCandidate(_ item: Item) -> Bool {
        item.seal == nil && (!item.isHeld || openMembers(item).isEmpty)
    }

    /// At the limit for a subject and class, its oldest candidate of that class; at the limit in all, the oldest
    /// candidate of the subject with the most open bursts, ties to the earlier first sighting, then the first opened.
    mutating func makeRoom(_ subject: Subject, kind: Substring, time: Date) {
        let limit = Burst.Seal(reason: .limit, time: time)
        let sameGroup = items.indices.filter {
            items[$0].seal == nil && items[$0].isOf(subject) && Self.kind(items[$0].line) == kind
        }
        if sameGroup.count >= configuration.openBurstsPerSubjectAndClass,
           let oldest = oldest(sameGroup.filter { isCandidate(items[$0]) })
        {
            items[oldest].seal = limit
        }
        let open = items.indices.filter { items[$0].seal == nil }
        guard open.count >= configuration.openBursts else { return }
        func openOfSubject(_ index: Int) -> Int {
            open.count { items[$0].hasSubject(of: items[index]) }
        }
        let most = open.filter { isCandidate(items[$0]) }.map(openOfSubject).max()
        if let most, let oldest = oldest(open.filter { isCandidate(items[$0]) && openOfSubject($0) == most }) {
            items[oldest].seal = limit
        }
    }

    func oldest(_ indices: [Int]) -> Int? {
        indices.min { one, two in
            let first = earliest(items[one])?.time ?? items[one].activity
            let second = earliest(items[two])?.time ?? items[two].activity
            return first < second || (first == second && items[one].serial < items[two].serial)
        }
    }
}
