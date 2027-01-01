// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightStore
import Testing

struct LiveReportTests {
    private enum Writing {
        case nothing, vitals, vitalsAndConnections
    }

    private struct Row {
        let report: LiveReport
        let writing: Writing
        let sentence: String?

        init(_ input: LiveReport, _ open: Bool, _ writing: Writing, _ sentence: String?) {
            var report = input
            report.hasStore = open
            self.report = report
            self.writing = writing
            self.sentence = sentence
        }
    }

    private let paused = "Sight isn't recording new connections."

    private func rows(with days: LiveDays) -> [Row] {
        let opening = "Sight is opening its record."
        let clearing = "Today's connections can't be shown yet. Sight is clearing stored data first."
        let failed = "Today's connections can't be shown yet. Sight couldn't clear stored data. "
            + "It tries again within the hour."
        let closed = "Sight couldn't open its stored data. "
        let common = "Sight isn't adding to the record, but vitals are still live."
        let newer = closed + "A newer version of Sight saved this record. " + common
        let damage = closed + "The record may be damaged. " + common
        let copy = "This copy of Sight isn't recording. "
        let second = copy + "Another copy was already open, so this one only shows live vitals."
        let unknown = copy + "Sight couldn't tell whether another copy was open, so this one only shows live vitals."
        let lists = paused + " It couldn't read the lists it needs to recognize agents and browsers."
        let held = paused + " It can't use the new list of browsers yet."
        let long = paused + " It still can't use the new list of browsers. Recording may not resume on its own."
        let retry = paused + " Sight keeps trying, but there may be gaps in the record."
        let unreadable = LiveReport(standing: .storeNotOpen, failure: .failedIntegrityCheck, hasPlace: true)
        let refused = LiveReport(standing: .pipelineNotOpen, clearing: .clearingFailed)
        let writing = LiveReport(standing: .recording, clearing: .clearingFailed)
        return [
            Row(.init(standing: .notStarted), false, .nothing, opening),
            Row(.init(standing: .starting), false, .nothing, opening),
            Row(.init(standing: .secondCopy), false, .nothing, second),
            Row(.init(standing: .storeNotOpen, hasPlace: true), false, .nothing, closed + common),
            Row(.init(standing: .storeNotOpen, failure: .newerSchema, hasPlace: true), false, .nothing, newer),
            Row(unreadable, false, .nothing, damage),
            Row(.init(standing: .storeNotOpen), false, .nothing, unknown),
            Row(.init(standing: .storeNotOpen), true, .vitals, paused),
            Row(.init(standing: .noLists), true, .vitals, lists),
            Row(.init(standing: .noLists, hold: .defaultBrowserUnknown), true, .vitals, retry),
            Row(.init(standing: .opening), true, .nothing, opening),
            Row(.init(standing: .opening, deleting: true), true, .nothing, clearing),
            Row(.init(standing: .pipelineNotOpen), true, .vitals, paused),
            Row(refused, true, .vitals, failed),
            Row(.init(standing: .recording, hold: .forLists), true, .vitals, held),
            Row(.init(standing: .recording, hold: .forListsSinceLong), true, .vitals, long),
            Row(.init(standing: .recording, consecutiveFailures: 1), true, .vitals, retry),
            Row(.init(standing: .recording, clearing: .clearing), true, .vitalsAndConnections, clearing),
            Row(writing, true, .vitalsAndConnections, failed),
            Row(.init(standing: .recording, days: days), true, .vitalsAndConnections, nil),
            Row(.init(standing: .over), false, .nothing, paused),
        ]
    }

    @MainActor
    @Test func `what is open, what is being written and what the pages say`() async throws {
        let run = try RecordingPagesTests.Run(RecordingRig())
        try await run.start()
        let rows = try rows(with: #require(run.pages.report.days))
        await run.stop()
        #expect(Set(rows.map(\.report.standing)) == Set(LiveStanding.allCases))
        for row in rows {
            let notice = row.report.notice
            #expect(notice?.line == row.sentence)
            if row.report.hasStore {
                #expect(notice?.title != LedgerNotice.notOpened.title.text)
            }
            if row.writing == .vitalsAndConnections {
                #expect(notice?.title != paused)
            }
        }
    }

    @Test(arguments: [nil, Int64(1_200_000_000)])
    func `a clearing failure comes first whether or not connections are still being written`(needed: Int64?) {
        let formatter = SightFormatter(
            locale: .autoupdatingCurrent, calendar: .autoupdatingCurrent, timeZone: .autoupdatingCurrent
        )
        let words = LedgerNotice(.noRoom(needed: needed), formatter: formatter)
        for hold in [nil] + LiveHold.allCases.map(Optional.some) {
            var report = LiveReport(
                standing: .recording, hasStore: true, hold: hold, clearing: .noRoom(needed: needed)
            )
            #expect(report.notice?.title == words.title.text)
            #expect(report.notice?.detail == words.detail?.text)
            report.standing = .opening
            report.deleting = true
            #expect(report.notice?.title == words.title.text)
            #expect(report.notice?.detail == words.detail?.text)
        }
    }
}
