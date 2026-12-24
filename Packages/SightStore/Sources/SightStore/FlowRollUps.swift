// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightFlows

/// The roll-ups: what each minute counts by destination, and each hour by class of destination, inside a transaction
/// or a snapshot the caller holds (store.md §15.10).
///
/// A minute or an hour is only ever made whole, from the connections first seen in it as they stand. Every change of a
/// connection takes a new revision, so the revisions given since the last time say which minutes and hours to make
/// again, whatever changed: a late connection, an end, a revision or a far end cleared. Making one again when nothing
/// changed gives the same.
struct FlowRollUps {
    /// The rows of one minute or one hour.
    typealias Rows = [RollUpKey: RollUpCounts]

    /// The most changed connections one step reads, and the most hours it makes again. The hours are what a step costs:
    /// each is made whole, however little of it changed.
    static let connectionsPerStep = 2000
    static let hoursPerStep = 4

    private let connection: Database
    private let classifier: DestinationClassifier

    /// Every change up to this revision is in the stored roll-ups.
    private let through: Int64

    /// The revision the next change takes.
    private let next: Int64

    /// The time ages are measured from, or `nil` while nothing has been old enough to delete.
    private let reference: Double?

    /// The class of each destination met so far, by its row's id.
    private var kinds: [Int64: RollUpKey.Place] = [:]

    init(_ connection: Database, classifier: DestinationClassifier) throws {
        self.connection = connection
        self.classifier = classifier
        let statement = try connection.cachedStatement(sql: StoreSQL.rollUpMarks)
        guard let marks = try FlowRow.fetchOne(statement, [:]) else { throw FlowRowRefusal.missing }
        through = try marks.value("through")
        next = try marks.value("next_rev")
        reference = try marks.optional("retention_reference")
    }

    // MARK: - The job

    /// What the steps of one call have done so far.
    struct Progress {
        /// Whether every change there is was taken.
        fileprivate(set) var isAll = false

        /// Each minute made again, with the revision the next change took then: every change before it is in the minute
        /// and in its hour, which is made in the same step.
        fileprivate var made: [Int64: Int64] = [:]
    }

    /// Takes connections changed since the saved revision, makes the minutes and the hours they were first seen in
    /// again, and saves how far every change is taken.
    ///
    /// What ends together ends in no order, so changes of a few hours lie all through the others. A step takes those of
    /// the first hours it meets and leaves the rest, and passes over what an earlier step of the call has made. The
    /// saved revision stays before the first change that is left: cut off there, the next call makes some hours twice
    /// and misses nothing.
    mutating func step(after earlier: Progress = Progress()) throws -> Progress {
        let statement = try connection.cachedStatement(sql: StoreSQL.rollUpChanged)
        let changes = try FlowRow.fetchAll(statement, ["after": through, "limit": Self.connectionsPerStep])
        var progress = earlier
        var reached = through
        var isLeft = false
        var minutes: Set<Int64> = []
        var hours: Set<Int64> = []
        for change in changes {
            let revision: Int64 = try change.value("rev")
            let firstSeen: Double = try change.value("first_seen")
            if let minute = RollUpTier.minute.start(of: firstSeen), let hour = RollUpTier.hour.start(of: firstSeen),
               progress.made[minute] ?? 0 <= revision
            {
                if hours.contains(hour) || hours.count < Self.hoursPerStep {
                    minutes.insert(minute)
                    hours.insert(hour)
                } else {
                    isLeft = true
                }
            }
            reached = isLeft ? reached : revision
        }
        try renew(.minute, minutes)
        try renew(.hour, hours)
        for minute in minutes {
            progress.made[minute] = next
        }
        progress.isAll = !isLeft && changes.count < Self.connectionsPerStep
        if progress.isAll {
            reached = next - 1
        }
        if reached > through {
            try connection.cachedStatement(sql: StoreSQL.rollUpSave).execute(arguments: ["through": reached])
        }
        return progress
    }

    /// Makes the minutes and the hours of what changed since they were last made again, now, where it was first seen
    /// before a time or in the same hour. Connections first seen before then may be deleted after it: every change up
    /// to this moment is counted.
    mutating func renew(firstSeenBefore time: Double) throws {
        guard let hour = RollUpTier.hour.start(of: time) else { return }
        let statement = try connection.cachedStatement(sql: StoreSQL.rollUpChangedIn)
        let changed = try Double.fetchAll(statement, arguments: [
            "after": through, "from": Int64.min, "to": hour + RollUpTier.hour.seconds,
        ])
        for tier in RollUpTier.allCases {
            try renew(tier, Set(changed.compactMap(tier.start)))
        }
    }

    /// Makes some minutes or hours again and writes what differs. One that cannot be made again stays as it is.
    private mutating func renew(_ tier: RollUpTier, _ starts: Set<Int64>) throws {
        for start in starts.sorted() {
            let stored = try stored(tier, at: start)
            if let made = try remade(tier, at: start, from: stored) {
                try replace(stored, with: made, tier, at: start)
            }
        }
    }

    // MARK: - A far end that was cleared

    /// Takes where some connections went out of the stored roll-ups, at once, now that their far ends were cleared:
    /// makes the minutes and the hours they were first seen in again. In one that cannot be made again nothing tells
    /// which row counted them, so none of its rows says where any connection went any more.
    mutating func forgetFarEnds(firstSeen: Set<Double>) throws {
        for tier in RollUpTier.allCases {
            for start in Set(firstSeen.compactMap(tier.start)).sorted() {
                let stored = try stored(tier, at: start)
                guard !stored.isEmpty else { continue }
                let wanted = try remade(tier, at: start, from: stored) ?? Self.withPlacesNotKept(stored)
                try replace(stored, with: wanted, tier, at: start)
            }
        }
    }

    /// The same for connections that turned out to be another actor's or another session's and keep their far ends, in
    /// the minutes and the hours that cannot be made again. A row of theirs goes on counting such a connection under
    /// what it had, and were the other one named as a browser's later, nothing would tell which. The rest the job makes
    /// again.
    ///
    /// Nothing is deleted that was first seen after the time ages are measured from: one that begins later lost none.
    mutating func forgetPlacesWhereShort(firstSeen: Set<Double>) throws {
        guard let reference else { return }
        for tier in RollUpTier.allCases {
            for start in Set(firstSeen.compactMap(tier.start)).sorted() where Double(start) < reference {
                let stored = try stored(tier, at: start)
                if try !stored.isEmpty && remade(tier, at: start, from: stored) == nil {
                    try replace(stored, with: Self.withPlacesNotKept(stored), tier, at: start)
                }
            }
        }
    }

    private static func withPlacesNotKept(_ rows: Rows) -> Rows {
        var folded: Rows = [:]
        for (key, counts) in rows {
            folded[key.withPlaceNotKept, default: RollUpCounts()].add(counts)
        }
        return folded
    }

    // MARK: - Reading

    /// The minutes or the hours of a span as they stand now, by their start: as stored, but for those changed since,
    /// which are made again here and not written.
    mutating func current(_ tier: RollUpTier, in starts: Range<Int64>) throws -> [Int64: Rows] {
        var rows = try stored(tier, in: starts)
        let statement = try connection.cachedStatement(sql: StoreSQL.rollUpChangedIn)
        let changed = try Double.fetchAll(statement, arguments: [
            "after": through, "from": starts.lowerBound, "to": starts.upperBound,
        ])
        for start in Set(changed.compactMap(tier.start)) {
            if let made = try remade(tier, at: start, from: rows[start] ?? [:]) {
                rows[start] = made
            }
        }
        return rows
    }

    // MARK: - Making one

    /// What a minute or an hour says when it is made again from its connections, or `nil` where the stored rows stand:
    /// connections they counted were deleted since, which shows in their counting more than there are; or it is past
    /// the time it is kept for.
    private mutating func remade(_ tier: RollUpTier, at start: Int64, from stored: Rows) throws -> Rows? {
        if let reference, Double(start) < reference - Double(tier.kept) {
            return nil
        }
        let made = try made(tier, at: start)
        let counted = { (rows: Rows) in rows.values.reduce(0) { $0 + $1.connections } }
        return counted(made) >= counted(stored) ? made : nil
    }

    private mutating func made(_ tier: RollUpTier, at start: Int64) throws -> Rows {
        let statement = try connection.cachedStatement(sql: StoreSQL.rollUpTotals)
        var made: Rows = [:]
        for row in try FlowRow.fetchAll(statement, ["from": start, "to": start + tier.seconds]) {
            let destination: Int64? = try row.optional("destination")
            let place = try tier == .minute ? .destination(destination) : kind(of: destination)
            let key = try RollUpKey(
                source: row.value("source"),
                actor: row.value("actor"),
                session: row.optional("session"),
                place: place
            )
            try made[key, default: RollUpCounts()].add(RollUpCounts(row))
        }
        return made
    }

    /// The class of a destination's row. A key this version cannot read is one the knowledge base did not name.
    private mutating func kind(of destination: Int64?) throws -> RollUpKey.Place {
        guard let destination else { return .kind(DestinationClass.notKnown.code, service: nil) }
        if let known = kinds[destination] {
            return known
        }
        let statement = try connection.cachedStatement(sql: StoreSQL.destinationKey)
        let bytes = try Data.fetchOne(statement, arguments: ["id": destination]) ?? Data()
        let key = try? DestinationKey(bytes: Array(bytes))
        let found = key.map(classifier.classify) ?? (.unrecognized, nil)
        let kind = RollUpKey.Place.kind(found.destinations.code, service: found.service)
        kinds[destination] = kind
        return kind
    }

    // MARK: - The stored rows

    private func stored(_ tier: RollUpTier, at start: Int64) throws -> Rows {
        try stored(tier, in: start ..< start + tier.seconds)[start] ?? [:]
    }

    private func stored(_ tier: RollUpTier, in starts: Range<Int64>) throws -> [Int64: Rows] {
        let statement = switch tier {
        case .minute: try connection.cachedStatement(sql: StoreSQL.minutesStored)
        case .hour: try connection.cachedStatement(sql: StoreSQL.hoursStored)
        }
        var stored: [Int64: Rows] = [:]
        for row in try FlowRow.fetchAll(statement, ["from": starts.lowerBound, "to": starts.upperBound]) {
            let place: RollUpKey.Place = switch tier {
            case .minute: try .destination(row.optional("destination"))
            case .hour: try .kind(row.value("class"), service: row.optional("service_key"))
            }
            let key = try RollUpKey(
                source: row.value("source"),
                actor: row.value("actor"),
                session: row.optional("session"),
                place: place
            )
            let start: Int64 = try row.value("start")
            stored[start, default: [:]][key] = try RollUpCounts(row)
        }
        return stored
    }

    /// Writes the rows of a minute or an hour that differ from what is stored, and no other.
    private func replace(_ stored: Rows, with wanted: Rows, _ tier: RollUpTier, at start: Int64) throws {
        for key in stored.keys where wanted[key] == nil {
            try Self.delete(tier, connection).execute(arguments: key.columns(from: start).arguments)
        }
        for (key, counts) in wanted where stored[key] != counts {
            try Self.store(tier, connection).execute(arguments: (key.columns(from: start) + counts.columns).arguments)
        }
    }

    /// The statement that writes one row, new or in the place of the one its key has.
    static func store(_ tier: RollUpTier, _ connection: Database) throws -> Statement {
        switch tier {
        case .minute: try connection.cachedStatement(sql: StoreSQL.minuteStore)
        case .hour: try connection.cachedStatement(sql: StoreSQL.hourStore)
        }
    }

    private static func delete(_ tier: RollUpTier, _ connection: Database) throws -> Statement {
        switch tier {
        case .minute: try connection.cachedStatement(sql: StoreSQL.minuteDelete)
        case .hour: try connection.cachedStatement(sql: StoreSQL.hourDelete)
        }
    }
}
