// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy

/// The rules of the reference, each written as plainly as it can be.
extension ReferenceGrouper {
    static func line(_ record: ConnectionActivity) -> String {
        if let hold = record.hold {
            return "held \(hold.id.rawValue)"
        }
        if record.verdict == .stop {
            return "stopped \(record.reason.map { "\($0.rawValue)" } ?? "-")"
        }
        return "flowing"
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
        }
    }

    func firstSighting(_ item: Item) -> ConnectionActivity? {
        item.everJoined.compactMap { firstRecords[$0] }.min { one, two in
            one.firstSeen < two.firstSeen || (one.firstSeen == two.firstSeen && one.id.rawValue < two.id.rawValue)
        }
    }

    func newestSighting(_ item: Item) -> ConnectionActivity? {
        item.everJoined.compactMap { firstRecords[$0] }.max { one, two in
            one.firstSeen < two.firstSeen || (one.firstSeen == two.firstSeen && one.id.rawValue < two.id.rawValue)
        }
    }

    func openMembers(_ item: Item) -> [ConnectionID] {
        item.members.filter { latestRecords[$0]?.end == nil }
    }

    func dueSeal(_ item: Item) -> Burst.Seal {
        let span = (firstSighting(item)?.firstSeen ?? item.activity).adding(configuration.span)
        let quiet = item.activity.adding(configuration.quiet)
        if openMembers(item).isEmpty, quiet < span {
            return Burst.Seal(reason: .quiet, time: quiet)
        }
        return Burst.Seal(reason: .span, time: span)
    }

    mutating func sweep(_ limit: Date, inclusive: Bool) {
        for index in items.indices where items[index].seal == nil {
            let due = dueSeal(items[index])
            if inclusive ? due.time <= limit : due.time < limit {
                items[index].seal = due
            }
        }
    }

    mutating func place(
        _ record: ConnectionActivity,
        line: String,
        actor: ActorID,
        session: SessionID?,
        place: String
    ) -> Int {
        let firstSeen = firstRecords[record.id]?.firstSeen ?? record.firstSeen
        let serial = UInt64(items.count + 1)
        let make = { (seal: Burst.Seal?) in
            Item(
                serial: serial,
                actor: actor,
                session: session,
                place: place,
                line: line,
                stopReason: record.hold == nil && record.verdict == .stop ? record.reason : nil,
                destination: record.destination,
                subject: record.subject,
                hold: record.hold,
                activity: Self.moment(.connection(record)) ?? record.lastSeen,
                seal: seal
            )
        }
        if let gap = latestGap, firstSeen <= gap.from {
            items.append(make(Burst.Seal(reason: .gap(gap.reason), time: gap.from)))
            return items.count - 1
        }
        if let index = items.firstIndex(where: {
            $0.seal == nil && $0.actor == actor && $0.session == session && $0.place == place && $0.line == line
        }) {
            let item = items[index]
            let span = (firstSighting(item)?.firstSeen ?? item.activity).adding(configuration.span)
            let quiet = item.activity.adding(configuration.quiet)
            if firstSeen < span, !openMembers(item).isEmpty || firstSeen <= quiet {
                return index
            }
            items[index].seal = dueSeal(item)
        }
        let limit = Burst.Seal(reason: .limit, time: frontier ?? firstSeen)
        let sameGroup = items.indices.filter {
            items[$0].seal == nil && items[$0].actor == actor && items[$0].session == session
                && Self.kind(items[$0].line) == Self.kind(line)
        }
        if sameGroup.count >= configuration.openBurstsPerSubjectAndClass, let oldest = oldest(sameGroup) {
            items[oldest].seal = limit
        }
        let open = items.indices.filter { items[$0].seal == nil }
        if open.count >= configuration.openBursts, let oldest = oldest(open) {
            items[oldest].seal = limit
        }
        items.append(make(nil))
        return items.count - 1
    }

    func oldest(_ indices: [Int]) -> Int? {
        indices.min { one, two in
            let first = firstSighting(items[one])?.firstSeen ?? items[one].activity
            let second = firstSighting(items[two])?.firstSeen ?? items[two].activity
            return first < second || (first == second && items[one].serial < items[two].serial)
        }
    }
}
