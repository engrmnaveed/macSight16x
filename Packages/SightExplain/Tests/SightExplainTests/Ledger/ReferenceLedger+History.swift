// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet

extension ReferenceLedger {
    /// When a connection was first seen, and which it is.
    struct Sighting: Comparable {
        let time: Date
        let id: String

        static func < (one: Sighting, two: Sighting) -> Bool {
            (one.time, one.id) < (two.time, two.id)
        }
    }

    /// A count a record gives, and whether it is the whole count.
    private struct Count {
        let moment: Date
        let number: UInt64
        let isWhole: Bool
    }

    /// Every record of one connection, in time order. What it is said to be is asked of the whole list each time.
    struct History {
        let records: [ConnectionActivity]

        var first: ConnectionActivity {
            records[0]
        }

        var last: ConnectionActivity {
            records[records.count - 1]
        }

        var isOpen: Bool {
            last.end == nil
        }

        var lastActivity: Date {
            records.map(\.moment).max() ?? last.moment
        }

        /// Whether any record says it was open at some moment from `start` on: a sighting, or an end that was seen.
        /// One it was only found gone at says nothing of when it was open.
        func wasKnownOpen(since start: Date) -> Bool {
            records.contains { record in
                record.lastSeen >= start || record.end.map { $0.isExact && $0.time >= start } == true
            }
        }

        /// The latest moment any record says it was open: a sighting, or an end that was seen.
        var lastKnownOpen: Date {
            records.flatMap { record in
                [record.lastSeen] + (record.end.map { $0.isExact ? [$0.time] : [] } ?? [])
            }.max() ?? last.lastSeen
        }

        /// When it was first seen, and which it is: the order of connections.
        var sighting: Sighting {
            Sighting(time: first.firstSeen, id: first.id.rawValue.uuidString)
        }

        func seen(since start: Date) -> Date {
            max(first.firstSeen, start)
        }

        func isIn(_ scope: LedgerScope, since start: Date) -> Bool {
            guard isOpen || wasKnownOpen(since: start) else { return false }
            let subject = last.subject
            return switch scope {
            case .wholeDay: true
            case let .actor(actor, account): subject.id == actor && subject.account == account
            case let .session(session, actor, account, _):
                subject.session == session && subject.id == actor && subject.account == account
            }
        }

        // MARK: Where and who, by the latest record

        var place: LedgerPlace {
            Self.place(last)
        }

        private static func place(_ record: ConnectionActivity) -> LedgerPlace {
            LedgerPlace(record.destination, account: record.subject.account)
        }

        private static func areOneUser(_ one: ConnectionActivity, _ two: ConnectionActivity) -> Bool {
            one.subject.id == two.subject.id && one.subject.session == two.subject.session
                && one.subject.account == two.subject.account
        }

        /// The records from the end back for as long as `isSame` holds of each and the last.
        private func tail(_ isSame: (ConnectionActivity, ConnectionActivity) -> Bool) -> [ConnectionActivity] {
            records.reversed().prefix { isSame($0, last) }.reversed()
        }

        /// The records since it came to the user it is now of.
        var asThisUser: [ConnectionActivity] {
            tail(Self.areOneUser)
        }

        private var atThisPlace: [ConnectionActivity] {
            tail { Self.place($0) == Self.place($1) }
        }

        var firstContact: ConnectionActivity.FirstContact {
            let since = tail { Self.place($0) == Self.place($1) && Self.areOneUser($0, $1) }
            return since[0].firstContact
        }

        var host: HostName? {
            atThisPlace.compactMap { record -> HostName? in
                switch record.destination.naming {
                case let .service(_, _, .known(bound)): bound.host
                case let .host(bound): bound.host
                default: nil
                }
            }.last
        }

        var remote: Endpoint? {
            atThisPlace.compactMap { record -> Endpoint? in
                guard case let .known(end) = record.remote else { return nil }
                return Endpoint(address: end.address.ipv4MappedAsIPv4, port: end.port)
            }.last
        }

        var namesWereNotCovered: Bool {
            if case .address(_, .notCovered) = last.destination.naming {
                true
            } else {
                false
            }
        }

        /// The actor, and which of three things may be said of it: that it did it, nothing, or that a program left over
        /// from its session did.
        var userKey: [UInt8] {
            let roots = asThisUser.compactMap(\.subject.basis.sessionRootRunning)
            let standing: UInt8 = if roots.contains(.known(false)) {
                2
            } else if roots.contains(where: { !$0.isKnown }) {
                1
            } else {
                0
            }
            let id = last.subject.id.rawValue.uuid
            return [
                id.0, id.1, id.2, id.3, id.4, id.5, id.6, id.7,
                id.8, id.9, id.10, id.11, id.12, id.13, id.14, id.15, standing,
            ]
        }

        // MARK: How much

        func carried(_ side: KeyPath<ByteCounts, UInt64>, since start: Date) -> LedgerAmount {
            let counts = records.compactMap { record -> Count? in
                guard record.coverage.bytes != .inferred, case let .known(bytes) = record.bytes else { return nil }
                return Count(
                    moment: record.moment, number: bytes[keyPath: side], isWhole: record.coverage.bytes == .exact
                )
            }
            let latestGivesOne = last.bytes.isKnown && last.coverage.bytes != .inferred
            var why = UnknownReason.notReported
            if !latestGivesOne, last.coverage.bytes != .inferred, case .unknown(.notCovered) = last.bytes {
                why = .notCovered
            }
            guard let latest = counts.last else { return .notKnown(why) }
            let ended = last.end?.isExact ?? true
            let isWhole = latestGivesOne && ended && counts.allSatisfy(\.isWhole)
            if first.firstSeen >= start {
                return amount(latest.number, isWhole && first.firstSeenIsStart, why)
            }
            guard let base = counts.first(where: { $0.moment >= start }),
                  latest.number >= base.number else { return .notKnown(why) }
            let before = counts.last { $0.moment <= start }
            return amount(latest.number - base.number, isWhole && before?.number == base.number, why)
        }

        private func amount(_ number: UInt64, _ isWhole: Bool, _ why: UnknownReason) -> LedgerAmount {
            if isWhole {
                .exact(number)
            } else if number == 0 {
                .notKnown(why)
            } else {
                .atLeast(number)
            }
        }
    }
}

extension ConnectionActivity {
    /// The latest moment the record reports: its end if that is later than its last sighting.
    var moment: Date {
        max(end?.time ?? lastSeen, lastSeen)
    }
}
