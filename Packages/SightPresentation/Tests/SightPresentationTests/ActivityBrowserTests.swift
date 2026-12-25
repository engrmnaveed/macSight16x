// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightExplain
@testable import SightPresentation
@testable import SightUI
import Testing

/// A program found to be a browser only after places of it were seen, on the Activity page of a day of addresses
/// (views.md §12.4). Where a browser connects is not kept (docs/decisions.md #98), and the page does not wait for the
/// store to clear what was seen before Sight knew: it follows the rule the list by program has (`LedgerDay.browsers`).
@Suite(.hangCeiling)
@MainActor
struct ActivityBrowserTests {
    typealias Sampled = ActivitySampledDayTests
    typealias Programs = NetworkProgramsTests

    /// The timeline of these inputs, read up to the moment the feed is asked.
    static func timeline(_ inputs: [BurstGrouper.Input], depth: Depth = .glance) async throws -> ActivityTimeline {
        try await Sampled.read(
            Sampled.feed(.changes(coverage: .looks) { inputs + [.watermark(DemoActivity.watermark(at: $0))] }),
            depth: depth
        )
    }

    /// Every word a row of the table and its detail strip have.
    static func words(_ row: ActivityTableRow) -> String {
        let cells = [row.who, row.what, row.destination, row.destinationDetail]
            + [row.detail.who, row.detail.account, row.detail.tool, row.detail.host]
        return (cells.compactMap { $0?.spoken } + [row.detail.sentence.spoken, row.detail.port, row.detail.firstSeen]
            .compactMap(\.self)).joined(separator: " | ")
    }

    /// What was seen of a program before it was found to be a browser, and the lines it then has.
    struct Case: Sendable, CustomTestStringConvertible {
        let testDescription: String
        /// The last number of each address it was seen at, and this Mac's ports.
        var addresses: [UInt8] = []
        var ports: [UInt16] = []
        var isOpen = false
        let before: [String]
        let after: [String]
    }

    nonisolated static let cases = [
        Case(
            testDescription: "one address", addresses: [1],
            before: ["Arc was connected to an address."], after: ["Arc was online."]
        ),
        Case(
            testDescription: "two addresses", addresses: [1, 2],
            before: ["Arc was connected to 2 addresses."], after: ["Arc was online."]
        ),
        Case(
            testDescription: "one still open", addresses: [3], isOpen: true,
            before: ["Arc is connected to an address."], after: ["Arc is online.", "Arc was online."]
        ),
        Case(
            testDescription: "a port of this Mac", ports: [5000],
            before: ["Arc was connected to a program on this Mac."], after: ["Arc was online."]
        ),
    ]

    @Test(arguments: cases)
    func `a program found late to be a browser has no address on the page and no count of one`(
        _ row: Case
    ) async throws {
        let arc = try Programs.subject("Arc")
        let places = row.addresses.map(Programs.address) + row.ports.map(Programs.port)
        let seen = try places.map { try Programs.connection(by: arc, to: $0, isOpen: row.isOpen) }
        // The one address of a line stands for itself here, whatever the words that name it.
        let before = try await Self.timeline(seen).lines.map { line in
            row.addresses.reduce(line.spoken) { $0.replacing(Self.phrase($1), with: "an address") }
        }
        #expect(before == row.before)
        let found = try Programs.connection(by: arc, to: .ofBrowser)
        for inputs in [seen + [found], [found] + seen] {
            let timeline = try await Self.timeline(inputs)
            #expect(timeline.lines.map(\.spoken).sorted() == row.after)
            #expect(timeline.notes == [Sampled.looks], "a note on the names of addresses speaks of an address")
            let table = try await Self.timeline(inputs, depth: .detail)
            #expect(table.rows.count == seen.count + 1)
            for row in table.rows {
                #expect(row.destination.spoken == "Not kept" && row.destinationDetail == nil)
                #expect(!Self.words(row).contains("203.0.113.") && !Self.words(row).contains("this Mac"))
            }
        }
    }

    /// As a day goes: the page has told of the addresses, and nothing has been open there for an hour, when the program
    /// is found to be a browser.
    @Test func `lines already told lose their places when their program is found to be a browser`() async throws {
        let arc = try Programs.subject("Arc")
        let (start, end) = (NetworkDay.at(8, 0), NetworkDay.at(8, 1))
        let seen = try [1, 2].map {
            try Programs.connection(by: arc, to: Programs.address($0), from: start, until: end)
        }
        let found = try Programs.connection(by: arc, to: .ofBrowser)
        let (clock, now) = (Sampled.Base.Clock(NetworkDay.at(9, 0)), NetworkDay.now)
        let feed = Sampled.feed(.changes(coverage: .looks) { moment in
            (moment < now ? seen : seen + [found]) + [.watermark(DemoActivity.watermark(at: moment))]
        }, clock)
        #expect(try await Sampled.read(feed).lines.map(\.spoken) == ["Arc was connected to 2 addresses."])
        clock.set(now)
        let timeline = try await Sampled.read(feed)
        #expect(timeline.lines.map(\.spoken) == ["Arc was online.", "Arc was online."])
        #expect(timeline.notes == [Sampled.looks])
    }

    nonisolated static func phrase(_ address: UInt8) -> String {
        let naming = Destination.Naming.address(.ipv4(203, 0, 113, address), nameUnknown: .notCovered)
        let place = Destination(naming: naming, claim: nil, category: nil, ownerKnown: false)
        return Sentence(body: place.sentencePhrase(ActivityDemoTests.context)).text
    }

    /// What a page says of each program: the addresses it was connected to, and whether it used this Mac's own ports.
    struct Places: Equatable {
        var addresses: [String: Set<String>] = [:]
        var onThisMac: Set<String> = []
    }

    /// The two pages of one day say one thing of where each program was connected: the sampled day, with a program
    /// seen at two addresses and a port of this Mac before it was found to be a browser.
    @Test func `for one day the timeline and the list by program have the same places`() async throws {
        let arc = try Programs.subject("Arc")
        let late = try [Programs.address(1), Programs.address(2), Programs.port(5000), .ofBrowser].map {
            try Programs.connection(by: arc, to: $0)
        }
        let day = try ActivityDemoTests.activity(seenBy: .sampler).inputs(through: NetworkDay.now) + late
        #expect(try await Self.inTimeline(day) == Self.inList(day))
        // A day on which nothing were left out would pass the line above by itself.
        #expect(try await Self.inList(day).addresses["Arc"] == [])
        #expect(try await Self.inList(Array(day.dropLast())).addresses["Arc"]?.count == 2)
    }

    /// From the table, which has a row for each of the timeline's bursts.
    static func inTimeline(_ day: [BurstGrouper.Input]) async throws -> Places {
        var places = Places()
        for row in try await timeline(day, depth: .detail).rows {
            let who = row.who.spoken
            if row.destination.spoken == "This Mac" {
                places.onThisMac.insert(who)
            } else {
                places.addresses[who, default: []].formUnion([row.destinationDetail?.spoken].compactMap(\.self))
            }
        }
        return places
    }

    static func inList(_ day: [BurstGrouper.Input]) async throws -> Places {
        let programs = try await NetworkDay.programs(NetworkDayPageTests.page(day, coverage: .sampled))
        var places = Places()
        for row in programs.rows {
            places.addresses[row.name.spoken] = Set(row.lines.map(\.text.spoken))
        }
        places.onThisMac = Set(programs.thisMac.map { [$0.users.spoken] } ?? [])
        return places
    }
}
