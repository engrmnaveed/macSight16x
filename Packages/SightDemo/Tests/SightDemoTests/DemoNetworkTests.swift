// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightDemo
import SightExplain
import Testing

/// The sample day as a source of the destinations list tells it: each change once, going on from where it was told to,
/// and what `LedgerInputs` asks of every source.
struct DemoNetworkTests {
    let network: DemoNetwork

    init() throws {
        network = try DemoNetwork(scenario: Day.scenario, activity: Activity.make())
    }

    /// A ledger of what was told, each part applied as it came.
    static func day(_ parts: [LedgerInputs]) throws -> LedgerDay {
        var ledger = try DestinationLedger(start: #require(parts.first).position.book.start)
        for part in parts {
            ledger.apply(part.inputs)
        }
        return ledger.day
    }

    /// The day told at several moments, each going on from the one before.
    func parts(at moments: [Date]) -> [LedgerInputs] {
        moments.reduce(into: []) { parts, moment in
            parts.append(network.inputs(after: parts.last?.position, at: moment))
        }
    }

    // MARK: Each change once

    @Test func `told in parts, the day is the day told at once`() throws {
        let moments = [Day.at(0, 0), Day.at(3, 10), Day.at(3, 30), Day.at(8, 40), Day.at(9, 40, 20), Day.now]
        let parts = parts(at: moments)
        #expect(parts.map { $0.follows == nil } == [true, false, false, false, false, false])
        let whole = network.inputs(after: nil, at: Day.now)
        #expect(whole.follows == nil && whole.position == parts.last?.position)
        #expect(try Self.day(parts) == Self.day([whole]))
        #expect(try Self.day([whole]).entries.count == 28)
        let changes = parts.map { $0.inputs.count - 1 }
        #expect(changes.reduce(0, +) == whole.inputs.count - 1)
        #expect(changes.first == 0, "at midnight nothing has happened, and the book has begun")
        #expect(changes.dropFirst().allSatisfy { $0 > 0 }, "\(changes)")
    }

    @Test func `asked again at one moment, there is nothing new but the watermark`() {
        let first = network.inputs(after: nil, at: Day.now)
        let again = network.inputs(after: first.position, at: Day.now)
        #expect(again.follows == first.position && again.position == first.position)
        #expect(again.inputs.count == 1 && Activity.watermarks(again.inputs).count == 1)
    }

    /// With the clock set back, some of what was told has not happened yet, so the day is told from its start.
    @Test func `with the clock set back the day begins again`() throws {
        let later = network.inputs(after: nil, at: Day.now)
        let earlier = network.inputs(after: later.position, at: Day.at(8, 30))
        #expect(earlier.follows == nil && earlier.position.mark < later.position.mark)
        #expect(try Self.day([earlier]) == Self.day([network.inputs(after: nil, at: Day.at(8, 30))]))
    }

    @Test func `another book's position is never gone on from`() {
        let mark = network.inputs(after: nil, at: Day.now).position.mark
        for book in [
            LedgerBook(midnight: Day.scenario.dayStart, erased: nil, edition: 2),
            LedgerBook(midnight: Day.scenario.dayStart.addingTimeInterval(-86400), erased: nil, edition: 1),
        ] {
            let other = LedgerInputs(book: book, mark: mark, inputs: [], coverage: nil)
            #expect(network.inputs(after: other.position, at: Day.now).follows == nil)
        }
    }

    // MARK: What every source keeps to

    @Test func `the day begins at midnight, and its time not watched is among its inputs`() {
        let whole = network.inputs(after: nil, at: Day.now)
        #expect(whole.position.book.start == Day.scenario.dayStart && !whole.position.book.beganAtErase)
        #expect(whole.coverage == .exact && !whole.hasMore)
        #expect(Activity.gaps(whole.inputs).map(\.gap.reason) == [.notRunning])
        #expect(!Activity.looks(whole.inputs).isEmpty)
    }

    /// "New" is by the place the ledger lists: of an actor's connections to one place, only the first can be a first
    /// contact, whichever of the place's addresses it went to. A live source has to work its answers out for this.
    @Test func `only the first of an actor's connections to a place is a first contact`() {
        struct Contact: Hashable {
            let actor: ActorID
            let place: LedgerPlace
        }
        let records = Activity.everyRecord(network.inputs(after: nil, at: Day.now).inputs)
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
