// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightDemo
import SightExplain
import SightNet
import Testing

/// The sample day as the pages' source tells it: each change once, going on from where it was told to, and what
/// `LedgerInputs` asks of every source.
struct DemoDayTellingTests {
    let activity: DemoActivity
    let telling: DemoDayTelling

    init() throws {
        activity = try Activity.make()
        telling = DemoDayTelling(scenario: Day.scenario, activity: activity)
    }

    func inputs(after position: LedgerPosition?, at moment: Date) -> LedgerInputs {
        telling.tell(from: position, at: moment).inputs
    }

    /// The day of what was told, each part applied as it came, read at a moment.
    static func day(_ parts: [LedgerInputs], at moment: Date = Day.now) throws -> LedgerDay {
        var ledger = try DestinationLedger(start: #require(parts.first).position.book.start)
        for part in parts {
            ledger.apply(part.inputs)
        }
        return ledger.day(at: moment)
    }

    /// The day told at several moments, each going on from the one before.
    func parts(at moments: [Date]) -> [LedgerInputs] {
        moments.reduce(into: []) { parts, moment in
            parts.append(inputs(after: parts.last?.position, at: moment))
        }
    }

    // MARK: Each change once

    @Test func `told in parts, the day is the day told at once`() throws {
        let moments = [Day.at(0, 0), Day.at(3, 10), Day.at(3, 30), Day.at(8, 40), Day.at(9, 40, 20), Day.now]
        let parts = parts(at: moments)
        #expect(parts.map { $0.follows == nil } == [true, false, false, false, false, false])
        let whole = inputs(after: nil, at: Day.now)
        #expect(whole.follows == nil && whole.position == parts.last?.position)
        #expect(try Self.day(parts) == Self.day([whole]))
        #expect(try Self.day([whole]).entries.count == 28)
        let changes = parts.map { $0.inputs.count - 1 }
        #expect(changes.reduce(0, +) == whole.inputs.count - 1)
        #expect(changes.first == 0, "at midnight nothing has happened, and the book has begun")
        #expect(changes.dropFirst().allSatisfy { $0 > 0 }, "\(changes)")
    }

    @Test func `asked again at one moment, there is nothing new but the watermark`() {
        let first = inputs(after: nil, at: Day.now)
        let again = inputs(after: first.position, at: Day.now)
        #expect(again.follows == first.position && again.position == first.position)
        #expect(again.inputs.count == 1 && Activity.watermarks(again.inputs).count == 1)
    }

    /// With the clock set back, some of what was told has not happened yet, so the day is told from its start.
    @Test func `with the clock set back the day begins again`() throws {
        let later = inputs(after: nil, at: Day.now)
        let half = Day.at(8, 30)
        let earlier = inputs(after: later.position, at: half)
        #expect(earlier.follows == nil && earlier.position.mark < later.position.mark)
        #expect(try Self.day([earlier], at: half) == Self.day([inputs(after: nil, at: half)], at: half))
    }

    @Test func `another book's position is never gone on from`() {
        let mark = inputs(after: nil, at: Day.now).position.mark
        for book in [
            LedgerBook(midnight: Day.scenario.dayStart, erased: nil, edition: 2),
            LedgerBook(midnight: Day.scenario.dayStart.addingTimeInterval(-86400), erased: nil, edition: 1),
        ] {
            let other = LedgerInputs(book: book, mark: mark, inputs: [], coverage: nil, isOwnProcessesOnly: false)
            #expect(inputs(after: other.position, at: Day.now).follows == nil)
        }
    }

    // MARK: What a page is told besides

    /// The sessions are all of them each time, whatever was told before, and only those that had started.
    @Test func `each answer has every session that had started by then`() {
        let first = telling.tell(from: nil, at: Day.at(0, 0))
        #expect(first.begun.isEmpty)
        let now = telling.tell(from: first.inputs.position, at: Day.now)
        #expect(now.begun == activity.sessionStarts(through: Day.now) && !now.begun.isEmpty)
        #expect(telling.tell(from: now.inputs.position, at: Day.now).begun == now.begun)
        #expect(now.closed == nil && now.unreadable == 0)
    }

    /// As a page asks it, and what it lays itself out by before it does.
    @Test(arguments: DemoObserver.allCases)
    func `the source gives the same day, and says what its observer can know`(_ observer: DemoObserver) async throws {
        let telling = try DemoDayTelling(scenario: Day.scenario, activity: Activity.make(observer: observer))
        let source = telling.source
        #expect(source.coverage == DayCoverage([observer.capabilities]))
        #expect(source.coverage.canKnowNames == (observer == .everything))
        let half = try await source.tell(from: nil, at: Day.at(8, 30))
        let rest = try await source.tell(from: half.inputs.position, at: Day.now)
        #expect(rest.inputs.follows == half.inputs.position && rest.coverage == source.coverage)
        let whole = telling.tell(from: nil, at: Day.now).inputs
        #expect(try Self.day([half.inputs, rest.inputs]) == Self.day([whole]))
        #expect(await source.state().activity == .observing)
    }

    // MARK: What every source keeps to

    @Test func `the day begins at midnight, and its time not watched is among its inputs`() {
        let whole = inputs(after: nil, at: Day.now)
        #expect(whole.position.book.start == Day.scenario.dayStart && !whole.position.book.beganAtErase)
        #expect(whole.coverage == .exact && !whole.hasMore)
        #expect(Activity.gaps(whole.inputs).map(\.reason) == [.known(.notRunning)])
        #expect(!Activity.looks(whole.inputs).isEmpty)
    }

    /// The connections told of as they happen whose end was not seen, and whose last sighting is not the start of the
    /// gap they ended inside, until which their end would have been told, or their last record where that is later.
    static func endedWithNoWordOfWhen(_ inputs: [BurstGrouper.Input]) -> [ConnectionID] {
        let gaps = Activity.gaps(inputs).filter { $0.stream == .connections }
        let records = Activity.everyRecord(inputs)
        let whileOpen = Dictionary(grouping: records.filter { $0.end == nil }, by: \.id)
            .compactMapValues { $0.map(\.lastSeen).max() }
        return records.filter { record in
            guard record.interval == nil, let end = record.end, !end.isExact else { return false }
            let last = whileOpen[record.id] ?? record.firstSeen
            return !gaps.contains { $0.to == end.time && max($0.from, last) == record.lastSeen }
        }.map(\.id)
    }

    /// Every end of the sample day that was not seen is a looked-at connection's, OpenClaw's of the night, and its last
    /// sighting is of the night too. The same check sees a connection that breaks the rule, where one is put in.
    @Test func `where an end was not seen, the last sighting says until when the connection was open`() throws {
        let inputs = inputs(after: nil, at: Day.now).inputs
        #expect(Self.endedWithNoWordOfWhen(inputs).isEmpty)
        let unseen = Activity.everyRecord(inputs).filter { $0.end?.isExact == false }
        #expect(!unseen.isEmpty && unseen.allSatisfy { $0.interval != nil })
        #expect(unseen.allSatisfy { (Day.at(3, 0) ... Day.at(3, 25)).contains($0.lastSeen) })

        let night = try #require(Activity.gaps(inputs).first)
        let quiet = try #require(Activity.everyRecord(inputs).first { $0.interval == nil })
        let sinceMidnight = try quiet.lost(in: night, lastSeen: Day.at(0, 0))
        #expect(Self.endedWithNoWordOfWhen([.gap(night), .connection(sinceMidnight)]) == [quiet.id])
        let untilTheGap = try quiet.lost(in: night, lastSeen: night.from)
        #expect(Self.endedWithNoWordOfWhen([.gap(night), .connection(untilTheGap)]).isEmpty)
    }

    /// One first seen inside the gap it ended in was open later than the gap's start, and a record that gave the gap's
    /// start all the same would be refused, and the connection lost with it.
    @Test func `a connection first seen inside the gap was last seen at its own last record`() throws {
        let inputs = inputs(after: nil, at: Day.now).inputs
        let night = try #require(Activity.gaps(inputs).first)
        let quiet = try #require(Activity.everyRecord(inputs).first { $0.interval == nil })
        let first = night.from.addingTimeInterval(60)
        #expect(throws: InputRefusal.lastSeenBeforeFirstSeen) {
            try quiet.lost(in: night, firstSeen: first, lastSeen: night.from)
        }
        let atItsLast = try quiet.lost(in: night, firstSeen: first, lastSeen: first)
        #expect(Self.endedWithNoWordOfWhen([.gap(night), .connection(atItsLast)]).isEmpty)
        let atItsEnd = try quiet.lost(in: night, firstSeen: first, lastSeen: night.to)
        #expect(Self.endedWithNoWordOfWhen([.gap(night), .connection(atItsEnd)]) == [quiet.id])
    }

    /// "New" is by the place the ledger lists: of an actor's connections to one place, only the first can be a first
    /// contact, whichever of the place's addresses it went to. A live source has to work its answers out for this.
    @Test func `only the first of an actor's connections to a place is a first contact`() {
        struct Contact: Hashable {
            let actor: ActorID
            let place: LedgerPlace
        }
        let records = Activity.everyRecord(inputs(after: nil, at: Day.now).inputs)
        let byContact = Dictionary(grouping: records) { record in
            Contact(actor: record.subject.id, place: LedgerPlace(record.destination, account: record.subject.account))
        }
        var firsts = 0
        for connections in byContact.values {
            // A connection has a record for each of its changes, and all of them give one answer.
            let answers = Dictionary(grouping: connections, by: \.id).values.map { changes in
                (time: changes.map(\.firstSeen).min(), answers: Set(changes.map(\.firstContact.forActor)))
            }
            #expect(answers.allSatisfy { $0.answers.count == 1 })
            let new = answers.filter { $0.answers.contains(.known(true)) }
            firsts += new.count
            #expect(new.isEmpty || new.count == 1 && new.first?.time == answers.compactMap(\.time).min())
        }
        #expect(firsts == 2, "the toolchain's telemetry and the stopped upload")
        // The rule says something only where a place has several addresses.
        let addresses = Dictionary(grouping: records) { LedgerPlace($0.destination, account: $0.subject.account) }
            .mapValues { Set($0.map(\.remote)).count }
        #expect(addresses.values.contains { $0 > 1 })
    }
}

private extension ConnectionActivity {
    /// The same connection, made at midnight unless a test says when, and ended inside a gap, last seen open at a
    /// moment of the caller's.
    func lost(
        in gap: StreamGap, firstSeen: Date = Day.at(0, 0), lastSeen: Date
    ) throws(InputRefusal) -> ConnectionActivity {
        try ConnectionActivity(
            id: id, subject: subject, tool: tool, destination: destination, remote: remote, direction: direction,
            bytes: bytes, firstSeen: firstSeen, firstSeenIsStart: firstSeenIsStart, lastSeen: lastSeen,
            end: ConnectionEnd(time: gap.to, isExact: false), firstContact: firstContact, verdict: verdict,
            reason: reason, hold: hold, coverage: coverage, interval: interval
        )
    }
}
