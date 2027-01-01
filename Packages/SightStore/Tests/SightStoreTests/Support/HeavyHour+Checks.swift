// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightExplain
@testable import SightFlows
import SightNet
@testable import SightStore
import Testing

extension HeavyHour {
    private static let span = Made.time(0) ..< Made.time(3600)

    func checkSignatures(in store: FlowStore, known: Bool) async throws {
        let page = try await store.connections(.all, firstSeenIn: Made.time(5) ..< Made.time(6), limit: lives.count)
        for life in signedLate {
            let row = try #require(page.records.first { $0.facts.connection == life.first.id })
            let process = try #require(row.attribution.process)
            let made = life.program.made
            try #require(process.key == made.key && row.facts.end?.time == Made.time(35))
            #expect(process.signing == (known ? .known(Made.signing(made.identifier)) : .unknown(.notReported)))
            #expect(life.matchesPlace(row.facts, row.destination, afterChange: known))
        }
    }

    func check(_ store: FlowStore) async throws {
        let page = try await store.changes(after: 0, limit: lives.count + 1)
        try #require(!page.isCut && page.unreadable == 0 && page.records.count == lives.count)
        var rows: [ConnectionID: FlowRecord] = [:]
        var actors: [ActorID: FlowActor] = [:]
        for row in page.records {
            let previous = rows.updateValue(row, forKey: row.facts.connection)
            try #require(previous == nil)
            let actor = row.attribution.actor
            if let earlier = actors.updateValue(actor, forKey: row.actorID) {
                try #require(earlier == actor)
            }
        }
        let sessions = try await store.sessions(during: Self.span, limit: 100)
        try #require(sessions.unreadable == 0 && !sessions.isCut && sessions.sessions.count == 60)
        let roots = Dictionary(uniqueKeysWithValues: sessions.sessions.map { ($0.id, $0.session.root) })
        var ids: [ActorKey: ActorID] = [:]
        for life in lives {
            let stored = rows.removeValue(forKey: life.first.id)
            let row = try #require(stored)
            try #require(life.matches(row), "connection \(life.first.id)")
            let key = row.attribution.actor.key
            try #require(life.hasIdentity(key))
            if let earlier = ids.updateValue(row.actorID, forKey: key) {
                try #require(earlier == row.actorID)
            }
            try #require(row.sessionID.flatMap { roots[$0] } == life.program.made.session)
        }
        #expect(ids.count == actors.count)
        #expect(rows.isEmpty)
        try await Self.coverage(store.observation(over: Self.span))
        try await Self.sums(page.records, store)
        try await Self.telling(page.records, store)
    }

    private static func gaps() throws -> Set<FlowGapRecord> {
        var expected: Set<FlowGapRecord> = []
        for pause in breaks {
            for source in sources {
                let resync = pause.reason == .subscriberFellBehind
                if resync, source.provider != .sampling {
                    continue
                }
                let streams: [FlowStream] = source.provider == .sampling && !resync
                    ? [.connections, .processes] : [.connections]
                for stream in streams {
                    try expected.insert(FlowGapRecord(
                        source: source.provider, stream: stream, from: Made.time(Double(pause.span.lowerBound)),
                        to: Made.time(Double(pause.span.upperBound)), reason: .known(pause.reason)
                    ))
                }
            }
        }
        return expected
    }

    /// The run bounds, gap endpoints and minute boundaries are all whole seconds. A gap overrides a minute reading.
    /// Thus checking every half-open second proves the partition, including partial minutes on either side of a gap.
    private static func coverage(_ seen: FlowObservation) throws {
        try #require(seen.unreadable == 0 && seen.unrecognized == 0 && seen.runs.count == 4)
        let expected = try gaps()
        try #require(Set(seen.gaps) == expected && seen.gaps.count == expected.count)
        for source in sources {
            let runs = seen.runs.filter { $0.run.source == source.provider }
            try #require(runs.map(\.run.started) == [Made.time(0), Made.time(1830)])
            try #require(runs.map(\.progress.readThrough) == [Made.time(1800), Made.time(3600)])
            let gaps = seen.gaps.filter { $0.source == source.provider && $0.stream == .connections }
            for second in 0 ..< 3600 {
                let time = Made.time(Double(second))
                if gaps.contains(where: { $0.from <= time && time < $0.to }) {
                    continue
                }
                let run = try #require(runs.first { $0.run.started <= time && time < $0.progress.readThrough })
                let minute = Made.minute + Int64(second / 60 * 60)
                let reading = try #require(seen.coverage.first { $0.run == run.id && $0.minute == minute })
                let interval = watched.contains(second) ? Duration.seconds(1) : source.interval
                try #require(reading.state == .looking && reading.interval == (source.interval == nil ? nil : interval))
            }
        }
    }

    /// Check the whole key as well as each count. All connections ended, including the two ended inside gaps.
    private struct Group: Hashable {
        let start: Int64
        let source: ConnectionProviderID
        let actor: ActorID
        let session: SessionID?
        let place: PlainRollUps.Place
    }

    private static func sums(_ rows: [FlowRecord], _ store: FlowStore) async throws {
        let minutes = try await store.minutes(in: span)
        let hours = try await store.hours(in: span)
        try #require(minutes.unreadable == 0 && hours.unreadable == 0 && hours.unclassified == 0)
        var expected: [Group: [FlowRecord]] = [:]
        for row in rows {
            let place = try #require(row.destination.value)
            let start = Int64(row.facts.firstSeen.timeIntervalSince1970) / 60 * 60
            for (time, whereTo) in [
                (start, PlainRollUps.Place.known(place)),
                (Made.minute, .kind(place == .notKept ? .notKept : .unrecognized)),
            ] {
                let key = Group(
                    start: time, source: row.facts.source, actor: row.actorID, session: row.sessionID, place: whereTo
                )
                expected[key, default: []].append(row)
            }
        }
        var totals = expected.mapValues { records in
            let bytes = records.compactMap(\.facts.bytes.value)
            return FlowTally(
                connections: records.count, exactStarts: records.count(where: \.facts.firstSeenIsStart),
                ended: records.count(where: { $0.facts.end != nil }),
                bytes: bytes.isEmpty ? nil : ByteCounts(
                    sent: bytes.reduce(0) { $0 + $1.sent }, received: bytes.reduce(0) { $0 + $1.received }
                ), bytesUnknown: records.count - bytes.count
            )
        }
        try await persisted(totals, store)
        for minute in minutes.entries {
            guard case let .known(place) = minute.destination else {
                Issue.record("Missing place")
                return
            }
            let key = Group(
                start: minute.minute, source: minute.source, actor: minute.actorID,
                session: minute.sessionID, place: .known(place)
            )
            let tally = totals.removeValue(forKey: key)
            try #require(tally == minute.tally)
        }
        for hour in hours.entries {
            let key = try Group(
                start: hour.hour, source: hour.source, actor: hour.actorID,
                session: hour.sessionID, place: #require(PlainRollUps.Place(hour.destinations))
            )
            let tally = totals.removeValue(forKey: key)
            try #require(hour.serviceKey == nil && tally == hour.tally)
        }
        #expect(totals.isEmpty)
    }

    /// The reader above can make changed hours afresh. After the next due job, check both tables without that reader.
    private static func persisted(_ expected: [Group: FlowTally], _ store: FlowStore) async throws {
        try await store.runJobs(at: Made.time(3660))
        try await store.database.pool.read { database in
            let sqlProgress = "SELECT rolled_through_rev = next_rev - 1 FROM flow_progress"
            try #require(try Bool.fetchOne(database, sql: sqlProgress) == true)
            var left = expected
            let sql = """
            WITH totals AS (
              SELECT minute AS start, source, actor, session, destination, NULL AS class,
                     connections, exact_starts, ended, bytes_sent, bytes_received, bytes_unknown FROM flow_minute
              UNION ALL
              SELECT hour, source, actor, session, NULL, class,
                     connections, exact_starts, ended, bytes_sent, bytes_received, bytes_unknown FROM flow_hour
            )
            SELECT t.*, a.uuid AS who, s.uuid AS root, d.key AS place FROM totals t
              JOIN actor a ON a.id = t.actor LEFT JOIN session s ON s.id = t.session
              LEFT JOIN destination d ON d.id = t.destination
            """
            for row in try Row.fetchAll(database, sql: sql) {
                let place: PlainRollUps.Place
                if let kind: Int64 = row["class"] {
                    place = try .kind(DestinationClass(code: kind))
                } else {
                    let bytes: Data = try #require(row["place"] as Data?)
                    place = try .known(DestinationKey(bytes: Array(bytes)))
                }
                let root: UUID? = row["root"]
                let key = try Group(
                    start: row["start"], source: ConnectionProviderID(code: row["source"]),
                    actor: ActorID(rawValue: row["who"]), session: root.map(SessionID.init(rawValue:)), place: place
                )
                let found = left.removeValue(forKey: key)
                let tally = try #require(found)
                try #require(tally.connections == row["connections"] && tally.exactStarts == row["exact_starts"])
                try #require(tally.ended == row["ended"] && tally.bytesUnknown == row["bytes_unknown"])
                let sent: Int64? = row["bytes_sent"]
                let received: Int64? = row["bytes_received"]
                try #require(tally.bytes?.sent == sent.map(UInt64.init))
                try #require(tally.bytes?.received == received.map(UInt64.init))
            }
            #expect(left.isEmpty)
        }
    }

    /// A page hears first of the opening and then of the final record. Count each final report once across parts.
    private static func telling(_ rows: [FlowRecord], _ store: FlowStore) async throws {
        let names = DayNames(agents: [], browsers: PipelineAfternoon.longerList)
        let days = StoredDays(store: store, sources: sources, names: names, partSize: 499) { _ in Made.time(0) }
        var page = ToldPage(days)
        try await page.read(at: Made.time(3600))
        let told = try #require(page.telling)
        #expect(told.unreadable == 0 && told.closed == nil && page.parts > 1)
        #expect(told.sessions.browsers.count == 2)
        try checkGaps(page)
        var left = Dictionary(uniqueKeysWithValues: rows.map { ($0.facts.connection, $0) })
        var opened = Set<ConnectionID>()
        for record in page.connections {
            let row = try #require(left[record.id])
            try #require(record.subject.id == row.actorID && record.subject.session == row.sessionID)
            try #require(record.firstSeen == row.facts.firstSeen)
            try #require(record.firstSeenIsStart == row.facts.firstSeenIsStart)
            try #require(record.remote == (row.facts.remote.observed ?? .unknown(.notReported)))
            if opened.insert(record.id).inserted {
                try #require(record.end == nil && record.lastSeen == row.facts.firstSeen)
            }
            if let end = record.end {
                try #require(record.bytes == row.facts.bytes.observed && end.time == row.facts.end?.time)
                left.removeValue(forKey: record.id)
            }
        }
        #expect(left.isEmpty)
    }

    /// The page drops the source ID but tells one gap per source. Keep equal gaps from different sources twice.
    private static func checkGaps(_ page: ToldPage) throws {
        var left = try gaps().map { gap in
            let slept = gap.from == Made.time(Double(sleep.lowerBound))
            return try #require(StreamGap(
                stream: gap.stream == .connections ? .connections : .processes,
                from: gap.from, to: gap.to, reason: slept ? .unknown(.notReported) : gap.reason
            ))
        }
        for case let .gap(gap) in page.inputs {
            let offset = try #require(left.firstIndex(of: gap))
            left.remove(at: offset)
        }
        #expect(left.isEmpty)
    }
}

extension HeavyHour.Life {
    /// Work straight from the script. A bug in the writer's actor key must not change the expected bytes too.
    func hasIdentity(_ key: ActorKey) -> Bool {
        guard !key.isTruncated else { return false }
        let made = program.made
        if let session = made.session {
            return key.kind == .registryAgent && key.payload.elementsEqual(session.agent.rawValue.utf8)
        }
        if let bundle = made.bundle {
            return key.kind == .appBundle && key.payload.elementsEqual(bundle.utf8)
        }
        return key.kind == .programPath && key.payload.elementsEqual(made.path.utf8)
    }

    func matchesPlace(_ facts: FlowFacts, _ destination: FlowFact<DestinationKey>, afterChange: Bool) -> Bool {
        let omit = program.omitted.map { afterChange || (!$0.joinsLater && $0 != .signedAfterEnd) } ?? false
        guard case let .known(remote) = first.remote else { return false }
        return facts.remote == (omit ? .unknown(.notKept) : FlowFact(first.remote))
            && facts.local == (omit ? .unknown(.notKept) : FlowFact(first.local))
            && facts.hostName == (omit ? .unknown(.notKept) : FlowFact(first.hostName))
            && destination == .known(omit ? .notKept : .address(remote.address))
    }

    func matches(_ row: FlowRecord) -> Bool {
        let facts = row.facts
        let omitted = program.omitted != nil
        let contact = FlowFact<Bool>.unknown(omitted ? .notKept : .notReported)
        let offset = Made.time(0).timeIntervalSince(StoreBench.streamTime(0))
        return facts.source == final.source && facts.process == .known(program.made.key)
            && facts.transport == .known(final.transport) && facts.direction == FlowFact(final.direction)
            && facts.firstSeen == final.firstSeen.addingTimeInterval(offset) && facts.sighted == final.sighted
            && facts.firstSeenIsStart == final.firstSeenIsStart && facts.bytes == FlowFact(final.bytes)
            && facts.lastSeen == final.lastSeen.addingTimeInterval(offset)
            && facts.end?.time == final.end?.time.addingTimeInterval(offset)
            && facts.end?.isExact == final.end?.isExact && facts.end?.isInsideGap == insideGap
            && matchesPlace(facts, row.destination, afterChange: true)
            && row.firstContact.forActor == contact && row.firstContact.forMac == contact
            && row.attribution.joinFlags.contains(.mayHaveLostSession) == (program.omitted == .lostSession)
    }
}
