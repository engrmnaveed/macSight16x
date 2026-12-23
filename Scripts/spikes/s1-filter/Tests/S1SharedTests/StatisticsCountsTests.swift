// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import S1Shared
import Testing

/// What the filter counts of the system's reports about open flows (piece E3): statistics reports with and without
/// counts, the closes that came without counts and what the flow's earlier reports had given, their ages, the lab
/// port's rows, and the time a report takes. The moments are given, so each time is exact.
struct StatisticsCountsTests {
    static let second: UInt64 = 1_000_000_000

    static func statistics(_ key: FlowKey, _ bytesIn: UInt64, _ bytesOut: UInt64) -> ReportFacts {
        ReportFacts(event: .statistics, action: .allow, key: key, bytesIn: bytesIn, bytesOut: bytesOut)
    }

    static func close(_ key: FlowKey, _ bytesIn: UInt64, _ bytesOut: UInt64) -> ReportFacts {
        ReportFacts(event: .flowClosed, action: .allow, key: key, bytesIn: bytesIn, bytesOut: bytesOut)
    }

    static func state() -> FilterState {
        FilterState(tableBits: 8, batchCapacity: 64)
    }

    @Test func `statistics reports are counted with and without counts, unheld and unasked`() {
        var state = Self.state()
        let asked = FlowKey(high: 1, low: 0)
        let notAsked = FlowKey(high: 2, low: 0)
        state.recordNewFlow(Samples.flow(key: asked), began: 0, reporting: .low)
        state.recordNewFlow(Samples.flow(key: notAsked), began: 0)
        state.recordReport(Self.statistics(asked, 5, 0))
        state.recordReport(Self.statistics(asked, 0, 5))
        state.recordReport(Self.statistics(asked, 0, 0))
        state.recordReport(Self.statistics(notAsked, 1, 1))
        state.recordReport(Self.statistics(FlowKey(high: 9, low: 0), 1, 1))
        // A report with no flow is counted as such, and as one of its event, alone.
        state.recordReport(ReportFacts(event: .statistics, action: .allow, key: nil, bytesIn: 7, bytesOut: 7))
        #expect(state.reports.statistics == 6)
        #expect(state.reports.statisticsWithBytes == 4)
        #expect(state.reports.statisticsWithoutBytes == 1)
        #expect(state.reports.statisticsNotHeld == 1)
        #expect(state.reports.statisticsNotAsked == 1)
        #expect(state.reports.withoutFlow == 1)
        // A statistics report closes nothing: its counts are in none of the closes', and the table keeps its flows.
        #expect(state.reports.flowClosed == 0)
        #expect(state.reports.bytesIn == 0 && state.reports.bytesOut == 0)
        #expect(state.tableStats.entries == 2)
    }

    /// Each close that comes without counts is one of four, and the four add up to all of them.
    @Test func `a close without counts is told by what the flow's statistics reports had given before it`() {
        var state = Self.state()
        let withCounts = FlowKey(high: 1, low: 0)
        let withZeros = FlowKey(high: 2, low: 0)
        let withNone = FlowKey(high: 3, low: 0)
        let notAsked = FlowKey(high: 4, low: 0)
        let counted = FlowKey(high: 5, low: 0)
        for key in [withCounts, withZeros, withNone, counted] {
            state.recordNewFlow(Samples.flow(key: key), began: 0, reporting: .high)
        }
        state.recordNewFlow(Samples.flow(key: notAsked), began: 0)
        state.recordReport(Self.statistics(withCounts, 10, 20))
        // A later report with no counts does not undo the earlier one's.
        state.recordReport(Self.statistics(withCounts, 0, 0))
        state.recordReport(Self.statistics(withZeros, 0, 0))
        state.recordReport(Self.statistics(counted, 1, 1))
        for key in [withCounts, withZeros, withNone, notAsked, FlowKey(high: 9, low: 0)] {
            state.recordReport(Self.close(key, 0, 0))
        }
        state.recordReport(Self.close(counted, 30, 40))
        let reports = state.reports
        #expect(reports.closedWithoutBytes == 5)
        #expect(reports.closedWithoutBytesAfterStatistics == 1)
        #expect(reports.closedWithoutBytesNoStatistics == 2)
        #expect(reports.closedWithoutBytesNotAsked == 1)
        #expect(reports.closedUnmatched == 1)
        #expect(reports.closedWithBytes == 1)
        #expect(reports.closedMatched == 5)
        // The ages are of the four the table held, whose starts are known.
        #expect(state.closedWithoutBytesAgeNs.recorded == 4)
    }

    @Test func `the age of a close without counts is the time since its flow began, and never less than nothing`() {
        var state = Self.state()
        let long = FlowKey(high: 1, low: 0)
        let counted = FlowKey(high: 2, low: 0)
        let back = FlowKey(high: 3, low: 0)
        state.recordNewFlow(Samples.flow(key: long), began: 10 * Self.second)
        state.recordNewFlow(Samples.flow(key: counted), began: 10 * Self.second)
        state.recordNewFlow(Samples.flow(key: back), began: 10 * Self.second)
        state.recordReport(Self.close(long, 0, 0), began: 13 * Self.second)
        state.recordReport(Self.close(counted, 1, 0), began: 100 * Self.second)
        #expect(state.closedWithoutBytesAgeNs.recorded == 1)
        #expect(state.closedWithoutBytesAgeNs.largest == 3 * Self.second)
        // A moment before the flow's own, which the clock does not give, counts as none rather than as an age of years.
        state.recordReport(Self.close(back, 0, 0), began: 9 * Self.second)
        #expect(state.closedWithoutBytesAgeNs.recorded == 2)
        #expect(state.closedWithoutBytesAgeNs.largest == 3 * Self.second)
    }

    @Test func `every report's time is recorded, whatever it is`() {
        var state = Self.state()
        let key = FlowKey(high: 1, low: 0)
        state.recordNewFlow(Samples.flow(key: key), began: 0)
        for event in [ReportFacts.Event.newFlow, .dataDecision, .statistics, .other, .flowClosed] {
            state.recordReport(ReportFacts(event: event, action: .allow, key: key, bytesIn: 0, bytesOut: 0))
        }
        state.recordReport(ReportFacts(event: .statistics, action: .allow, key: nil, bytesIn: 0, bytesOut: 0))
        #expect(state.reportNs.recorded == 6)
        // Begun later than now: no time, rather than one that wraps round.
        state.recordReport(ReportFacts(event: .other, action: .other, key: nil, bytesIn: 0, bytesOut: 0), began: .max)
        #expect(state.reportNs.recorded == 7)
        #expect(state.reportNs.largest < 60 * Self.second)
    }

    @Test func `a reset clears the counts, and keeps each open flow's start and marks`() {
        var state = Self.state()
        let key = FlowKey(high: 1, low: 0)
        state.recordNewFlow(Samples.flow(key: key), began: 5 * Self.second, reporting: .medium)
        state.recordReport(Self.statistics(key, 1, 1), began: 6 * Self.second)
        state.resetCounters()
        #expect(state.reports == ReportCounters())
        #expect(state.reportNs.recorded == 0)
        #expect(state.closedWithoutBytesAgeNs.recorded == 0)
        state.recordReport(Self.statistics(key, 0, 0), began: 7 * Self.second)
        #expect(state.reports.statisticsNotAsked == 0)
        state.recordReport(Self.close(key, 0, 0), began: 8 * Self.second)
        #expect(state.reports.closedWithoutBytesAfterStatistics == 1)
        #expect(state.closedWithoutBytesAgeNs.largest == 3 * Self.second)
        state.resetCounters()
        #expect(state.closedWithoutBytesAgeNs.recorded == 0)
    }

    // MARK: The lab port's rows

    @Test func `a lab row holds its statistics reports' number, last counts and times, and its close's time`() {
        var state = Self.state()
        let start = 100 * Self.second
        let flow = LabRowsTests.labFlow(1)
        let quiet = LabRowsTests.labFlow(2)
        state.recordNewFlow(flow, began: start, reporting: .high)
        state.recordNewFlow(quiet, began: start, reporting: .high)
        state.recordReport(Self.statistics(flow.key, 10, 20), began: start + 500)
        state.recordReport(Self.statistics(flow.key, 30, 40), began: start + 1000)
        state.recordReport(Self.statistics(flow.key, 50, 60), began: start + 1500)
        state.recordReport(Self.close(flow.key, 0, 0), began: start + 1700)
        state.recordReport(Self.close(quiet.key, 7, 8), began: start + 1800)
        let rows = HotCounts(state).labRows.report
        #expect(rows[0] == LabFlowRow(
            family: .ipv4, transport: .tcp, direction: .outbound, closed: true, bytesIn: 0, bytesOut: 0, closeNs: 1700,
            statistics: 3, statisticsBytesIn: 50, statisticsBytesOut: 60, firstStatisticsNs: 500,
            lastStatisticsNs: 1500, statisticsAfterClose: 0
        ))
        #expect(rows[1] == LabFlowRow(
            family: .ipv4, transport: .tcp, direction: .outbound, closed: true, bytesIn: 7, bytesOut: 8, closeNs: 1800
        ))
    }

    @Test func `a statistics report that comes after the close is in the row, and counted as after it`() {
        var state = Self.state()
        let flow = LabRowsTests.labFlow(1)
        state.recordNewFlow(flow, began: 1000, reporting: .high)
        state.recordReport(Self.statistics(flow.key, 1, 2), began: 1100)
        state.recordReport(Self.close(flow.key, 0, 0), began: 1200)
        state.recordReport(Self.statistics(flow.key, 3, 4), began: 1300)
        let row = state.labRows.report[0]
        #expect(row.closed && row.closeNs == 200)
        #expect(row.bytesIn == 0 && row.bytesOut == 0)
        #expect(row.statistics == 2 && row.statisticsAfterClose == 1)
        #expect(row.statisticsBytesIn == 3 && row.statisticsBytesOut == 4)
        #expect(row.firstStatisticsNs == 100 && row.lastStatisticsNs == 300)
        // The table had let the flow go at its close.
        #expect(state.reports.statisticsNotHeld == 1)
    }

    @Test func `a lab flow that found the flow table full has its statistics in its row, and no other flow's`() {
        var state = FilterState(tableBits: 4, batchCapacity: 64)
        var generator = SeededGenerator(seed: 3)
        for _ in 0 ..< 200 {
            let key = FlowKey(high: generator.next(), low: generator.next())
            state.recordNewFlow(Samples.flow(key: key, port: .other), began: 0)
        }
        let lab = LabRowsTests.labFlow(7)
        state.recordNewFlow(lab, began: 0, reporting: .low)
        state.recordReport(Self.statistics(lab.key, 4, 5), began: 50)
        state.recordReport(Self.statistics(FlowKey(high: 1, low: 1), 6, 7), began: 60)
        #expect(state.labRows.report.map(\.statistics) == [1])
        #expect(state.labRows.report.first?.statisticsBytesIn == 4)
        #expect(state.reports.statisticsNotHeld == 2)
    }

    @Test func `a statistics report of a flow to another port leaves the lab's rows alone`() {
        var state = Self.state()
        let other = FlowKey(high: 2, low: 0)
        state.recordNewFlow(LabRowsTests.labFlow(1), began: 0, reporting: .low)
        state.recordNewFlow(Samples.flow(key: other, port: .https), began: 0, reporting: .low)
        state.recordReport(Self.statistics(other, 4, 5), began: 50)
        #expect(state.labRows.report.map(\.statistics) == [0])
        #expect(state.reports.statisticsWithBytes == 1)
    }

    // MARK: Format 5

    @Test func `the format is 5, so that a host and a filter of format 4 do not read each other`() {
        #expect(ReportFormat.version == 5)
        #expect(FilterSnapshot().format == 5)
        #expect(HostReport().format == 5)
    }

    @Test func `the fields of format 5, filled from a working state, are copied, and pass the walk`() {
        var state = Self.state()
        let flow = LabRowsTests.labFlow(1)
        state.recordNewFlow(flow, began: 0, reporting: .high)
        state.recordReport(Self.statistics(flow.key, 1, 2), began: 10)
        state.recordReport(Self.close(flow.key, 0, 0), began: 20)
        var snapshot = Samples.snapshot
        snapshot.fill(from: HotCounts(state))
        #expect(snapshot.reports == state.reports)
        #expect(snapshot.reports.closedWithoutBytesAfterStatistics == 1)
        #expect(snapshot.reportNs == state.reportNs.record)
        #expect(snapshot.reportNs.count == 2)
        #expect(snapshot.closedWithoutBytesAgeNs == state.closedWithoutBytesAgeNs.record)
        #expect(snapshot.closedWithoutBytesAgeNs.maxNs == 20)
        #expect(snapshot.labFlows.map(\.statistics) == [1])
        let problems = SchemaWalker.problems(in: snapshot, named: "FilterSnapshot")
        #expect(problems.isEmpty, "\(problems)")
        // What the snapshot copies under the lock still holds no reference.
        #expect(_isPOD(HotCounts.self))
    }
}
