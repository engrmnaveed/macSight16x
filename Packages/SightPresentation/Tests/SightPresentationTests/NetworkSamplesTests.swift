// SPDX-License-Identifier: Apache-2.0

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
    private static func page() async throws -> NetworkPage {
        let base = ActivityDemoTests.context
        let network = try NetworkDay.network()
        let keeper = LedgerKeeper(
            source: LedgerSource { network.inputs(after: $0, at: $1) },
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
        let (made, sample) = try await (NetworkDay.list(Self.page()), NetworkDay.list(NetworkSamples.day))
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
}
