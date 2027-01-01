// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightFlows
import SightStore
import Testing

struct LiveReportTests {
    private enum Writing {
        case nothing, vitals, vitalsAndConnections
    }

    private func rows(with days: LiveDays) -> [(LiveReport, Bool, Writing, String?)] {
        let paused = "Sight isn't recording new connections."
        let opening = "Sight is opening its record."
        let clearing = "Today's connections can't be shown yet. Sight is clearing stored data first."
        let failed = "Today's connections can't be shown yet. Sight couldn't clear stored data. "
            + "It tries again within the hour."
        let notOpen = "Sight couldn't open its stored data. Sight isn't adding to the record, but vitals are still live."
        return [
            (.init(standing: .notStarted), false, .nothing, opening),
            (.init(standing: .starting), false, .nothing, opening),
            (.init(standing: .secondCopy), false, .nothing, "This copy of Sight isn't recording. "
                + "Another copy was already open, so this one only shows live vitals."),
            (.init(standing: .storeNotOpen, hasPlace: true), false, .nothing, notOpen),
            (.init(standing: .storeNotOpen, failure: .newerSchema, hasPlace: true), false, .nothing,
             "Sight couldn't open its stored data. A newer version of Sight saved this record. "
                 + "Sight isn't adding to the record, but vitals are still live."),
            (.init(standing: .storeNotOpen, failure: .failedIntegrityCheck, hasPlace: true), false, .nothing,
             "Sight couldn't open its stored data. The record may be damaged. "
                 + "Sight isn't adding to the record, but vitals are still live."),
            (.init(standing: .storeNotOpen), false, .nothing, "This copy of Sight isn't recording. "
                + "Sight couldn't tell whether another copy was open, so this one only shows live vitals."),
            (.init(standing: .storeNotOpen), true, .vitals, paused),
            (.init(standing: .noLists), true, .vitals,
             paused + " It couldn't read the lists it needs to recognize agents and browsers."),
            (.init(standing: .noLists, hold: .defaultBrowserUnknown), true, .vitals,
             paused + " Sight keeps trying, but there may be gaps in the record."),
            (.init(standing: .opening), true, .nothing, opening),
            (.init(standing: .opening, deleting: true), true, .nothing, clearing),
            (.init(standing: .pipelineNotOpen), true, .vitals, paused),
            (.init(standing: .pipelineNotOpen, clearing: .failed(.databaseFailed)), true, .vitals, failed),
            (.init(standing: .recording, hold: .forLists), true, .vitals,
             paused + " It can't use the new list of browsers yet."),
            (.init(standing: .recording, hold: .forListsSinceLong), true, .vitals,
             paused + " It still can't use the new list of browsers. Recording may not resume on its own."),
            (.init(standing: .recording, consecutiveFailures: 1), true, .vitals,
             paused + " Sight keeps trying, but there may be gaps in the record."),
            (.init(standing: .recording, clearing: .underWay), true, .vitalsAndConnections, clearing),
            (.init(standing: .recording, clearing: .failed(.databaseFailed)), true, .vitalsAndConnections, failed),
            (.init(standing: .recording, days: days), true, .vitalsAndConnections, nil),
            (.init(standing: .over), false, .nothing, paused),
        ]
    }

    @MainActor
    @Test func `what is open, what is being written and what the pages say`() async throws {
        let run = try RecordingPagesTests.Run(RecordingRig())
        try await run.start()
        let rows = try rows(with: #require(run.pages.report.days))
        await run.stop()
        #expect(Set(rows.map { $0.0.standing }) == Set(LiveStanding.allCases))
        for (input, open, writing, sentence) in rows {
            var report = input
            report.hasStore = open
            #expect(report.notice?.line == sentence)
            if open { #expect(report.notice?.title != LedgerNotice.notOpened.title.text) }
            if writing == .vitalsAndConnections { #expect(report.notice?.title != paused) }
        }
    }

    @Test(arguments: [nil, Int64(1_200_000_000)])
    func `a clearing failure comes first whether or not connections are still being written`(needed: Int64?) {
        let formatter = SightFormatter(
            locale: .autoupdatingCurrent, calendar: .autoupdatingCurrent, timeZone: .autoupdatingCurrent
        )
        let words = LedgerNotice(.noRoom(needed: needed), formatter: formatter)
        for hold in [nil] + LiveHold.allCases.map(Optional.some) {
            let report = LiveReport(
                standing: .recording, hasStore: true, hold: hold, clearing: .failed(.noRoom(needed: needed))
            )
            #expect(report.notice?.title == words.title.text)
            #expect(report.notice?.detail == words.detail?.text)
        }
    }
}
