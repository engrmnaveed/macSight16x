// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightExplain
@testable import SightPresentation
@testable import SightUI
import Testing

/// The samples B9 is drawn and read from, against the page the app makes of the same sample day, as whole values: every
/// word, every reading, every mark. So a picture that is compared with the app cannot show what the app does not say
/// (views.md §15.3).
@Suite(.timeLimit(.minutes(10)))
@MainActor
struct NetworkSamplesTests {
    /// The page of the sample day at 10:02 in the samples' own clock and numbers.
    private static func page(of network: DemoNetwork) async throws -> NetworkPage {
        try await page(names: network.names) { network.inputs(after: $0, at: $1) }
    }

    /// The page of any source's day, in the same clock and numbers.
    private static func page(
        names: Coverage? = nil,
        _ inputs: @escaping @Sendable (LedgerPosition?, Date) async -> LedgerInputs
    ) async throws -> NetworkPage {
        let base = ActivityDemoTests.context
        let keeper = LedgerKeeper(
            source: LedgerSource(names: names, inputs: inputs),
            context: SentenceContext(
                reserved: base.reserved, suffixes: base.suffixes, formatter: FixedRendering.formatter
            )
        )
        return try await LedgerKeeperTests.read(keeper).page
    }

    /// A row with its place on the page for its identity: a sample's is a word, and the feed's a number.
    private static func numbered(_ rows: [NetworkRow]) -> [NetworkRow] {
        rows.enumerated().map { place, row in
            NetworkRow(
                id: NetworkRow.Identity("\(place)"), group: row.group, form: row.form, title: row.title,
                titleContent: row.titleContent, detail: row.detail, detailContent: row.detailContent,
                users: row.users, data: row.data, firstSeen: row.firstSeen, status: row.status,
                statusText: row.statusText
            )
        }
    }

    @Test func `the samples of B9 are the page the app makes of the sample day`() async throws {
        let made = try await NetworkDay.list(Self.page(of: NetworkDay.network()))
        let sample = try NetworkDay.list(NetworkSamples.day)
        #expect(sample.headline == made.headline && sample.stopped == made.stopped)
        #expect(sample.notes == made.notes && sample.notListed == made.notListed)
        #expect(sample.fold == made.fold && sample.closing == made.closing)
        let (rows, samples) = (Self.numbered(made.ledger.rows), Self.numbered(sample.ledger.rows))
        #expect(samples.map(NetworkDay.cells) == rows.map(NetworkDay.cells))
        // The whole values: whatever the words do not show.
        for (sample, row) in zip(samples, rows) {
            #expect(sample == row, "\(NetworkDay.cells(row))")
        }
    }

    /// The same for a program's row.
    private static func numbered(_ rows: [NetworkProgramRow]) -> [NetworkProgramRow] {
        rows.enumerated().map { place, row in
            NetworkProgramRow(
                id: NetworkRow.Identity("\(place)"), actor: row.actor, name: row.name, title: row.title,
                lines: row.lines, linesWhenClosed: row.linesWhenClosed, moreWhenClosed: row.moreWhenClosed,
                moreWhenOpened: row.moreWhenOpened, notes: row.notes, lastSeen: row.lastSeen
            )
        }
    }

    @Test func `the samples of a day by program are the page the app makes of the sampled day`() async throws {
        let made = try await NetworkDay.list(Self.page(of: NetworkProgramsTests.sampled()))
        let sample = try NetworkDay.list(NetworkSamples.sampledDay)
        #expect(sample.headline == made.headline && sample.stopped == made.stopped && sample.notes == made.notes)
        #expect(sample.fold == made.fold && sample.notListed == made.notListed && sample.closing == made.closing)
        // Whose processes it covers is the source's to say, which `NetworkSampledDayTests` holds.
        #expect(sample.covers == made.covers)
        try Self.expect(NetworkDay.programs(.list(sample)), are: NetworkDay.programs(.list(made)))
    }

    /// The samples of the rows the sample day has none of are the card of a made-up day that has them.
    @Test func `the samples of every kind of row are the card the app makes of a day that has them`() async throws {
        let given = try LedgerInputs(
            book: NetworkDay.book(), mark: 1, inputs: NetworkCrowdedDay.inputs(), coverage: .sampled
        )
        let made = try await NetworkDay.list(Self.page { given.read(through: $1) })
        #expect(made.fold == NetworkSamples.crowdedFold && made.notListed == NetworkSamples.crowdedNotListed)
        let programs = try NetworkDay.programs(.list(made))
        try Self.expect(NetworkSamples.crowded, are: programs)
        // An open row lists no more than this many, and the sample has one that would.
        #expect(programs.rows.first?.lines.count == ProgramRow.placesOpened)
    }

    /// The whole values, whatever the words do not show.
    private static func expect(_ samples: NetworkPrograms, are made: NetworkPrograms) throws {
        #expect(samples.thisMac == made.thisMac && samples.rows.count == made.rows.count)
        for (sample, row) in zip(numbered(samples.rows), numbered(made.rows)) {
            #expect(sample == row, "\(NetworkProgramsTests.cells(row))")
        }
    }
}
