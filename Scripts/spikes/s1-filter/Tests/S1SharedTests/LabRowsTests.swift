// SPDX-License-Identifier: Apache-2.0

@testable import S1Shared
import Testing

/// The lab port's rows (piece E2): one per flow to the lab's port, in a table of 32 with a count of those not kept,
/// each with what its close report said, or that none came yet.
struct LabRowsTests {
    static func labFlow(_ index: Int, transport: Transport = .tcp, family: Family = .ipv4) -> NewFlow {
        var flow = Samples.flow(key: FlowKey(high: UInt64(index), low: 7), transport: transport, port: .lab)
        flow.family = family
        return flow
    }

    static func close(_ key: FlowKey, bytesIn: UInt64, bytesOut: UInt64) -> ReportFacts {
        ReportFacts(event: .flowClosed, action: .allow, key: key, bytesIn: bytesIn, bytesOut: bytesOut)
    }

    @Test func `each flow to the lab's port gets a row, in order, and its close fills it`() {
        var state = FilterState(tableBits: 8, batchCapacity: 64)
        let flows = [
            Self.labFlow(1, transport: .tcp, family: .ipv4),
            Self.labFlow(2, transport: .tcp, family: .ipv6),
            Self.labFlow(3, transport: .udp, family: .ipv4),
        ]
        for flow in flows {
            state.recordNewFlow(flow, began: 0)
        }
        // A flow to another port gets no row.
        state.recordNewFlow(Samples.flow(key: FlowKey(high: 99, low: 7), port: .https), began: 0)
        state.recordReport(Self.close(flows[0].key, bytesIn: 1_048_576, bytesOut: 8_388_608))
        // A close with no counts, as the system may give one.
        state.recordReport(Self.close(flows[1].key, bytesIn: 0, bytesOut: 0))
        let rows = HotCounts(state).labRows.report
        #expect(rows.count == 3)
        #expect(rows.map(\.family) == [.ipv4, .ipv6, .ipv4])
        #expect(rows.map(\.transport) == [.tcp, .tcp, .udp])
        #expect(rows.map(\.closed) == [true, true, false])
        #expect(rows[0].bytesIn == 1_048_576)
        #expect(rows[0].bytesOut == 8_388_608)
        #expect(rows[1].bytesIn == 0 && rows[1].bytesOut == 0)
        // The third has not closed: no bytes, and not closed, so a later snapshot tells whether its close came late.
        #expect(rows[2].bytesIn == 0)
        state.recordReport(Self.close(flows[2].key, bytesIn: 5, bytesOut: 6))
        let later = HotCounts(state).labRows.report
        #expect(later[2].closed)
        #expect(later[2].bytesOut == 6)
        #expect(HotCounts(state).labRows.notKept == 0)
    }

    @Test func `the table keeps 32 rows, counts the rest, and allocates no more`() {
        var state = FilterState(tableBits: 8, batchCapacity: 64)
        for index in 0 ..< 40 {
            state.recordNewFlow(Self.labFlow(index), began: 0)
        }
        #expect(LabRows.capacity == 32)
        #expect(state.labRows.used == 32)
        #expect(state.labRows.notKept == 8)
        // A flow past the cap has no row, so its close fills none; the first 32 still match theirs.
        state.recordReport(Self.close(Self.labFlow(35).key, bytesIn: 1, bytesOut: 1))
        state.recordReport(Self.close(Self.labFlow(31).key, bytesIn: 2, bytesOut: 3))
        let rows = state.labRows.report
        #expect(rows.count == 32)
        #expect(rows.filter(\.closed).count == 1)
        #expect(rows[31].bytesOut == 3)
    }

    @Test func `a reset empties the rows and their count, so that a scenario lists its own`() {
        var state = FilterState(tableBits: 8, batchCapacity: 64)
        for index in 0 ..< 34 {
            state.recordNewFlow(Self.labFlow(index), began: 0)
        }
        state.resetCounters()
        #expect(state.labRows.used == 0)
        #expect(state.labRows.notKept == 0)
        #expect(state.labRows.report.isEmpty)
        // A flow that began before the reset has no row after it; its close changes no row.
        state.recordReport(Self.close(Self.labFlow(1).key, bytesIn: 1, bytesOut: 1))
        state.recordNewFlow(Self.labFlow(50), began: 0)
        #expect(state.labRows.report.map(\.closed) == [false])
    }

    @Test func `a lab flow that found the flow table full still has its close in its row`() {
        var state = FilterState(tableBits: 4, batchCapacity: 64)
        var generator = SeededGenerator(seed: 3)
        // Fill the flow table with flows to another port.
        for _ in 0 ..< 200 {
            let key = FlowKey(high: generator.next(), low: generator.next())
            state.recordNewFlow(Samples.flow(key: key, port: .other), began: 0)
        }
        let lab = Self.labFlow(7)
        state.recordNewFlow(lab, began: 0)
        state.recordReport(Self.close(lab.key, bytesIn: 4, bytesOut: 5))
        #expect(state.labRows.report.first?.closed == true)
        #expect(state.labRows.report.first?.bytesIn == 4)
    }

    @Test func `a second close of the same flow finds its row again, and a row is found by its key alone`() {
        var rows = LabRows()
        let flow = Self.labFlow(1)
        rows.add(flow, began: 10)
        rows.add(Self.labFlow(2), began: 10)
        let first = rows.close(flow.key, bytesIn: 1, bytesOut: 2, now: 20)
        let second = rows.close(flow.key, bytesIn: 3, bytesOut: 4, now: 30)
        let unknown = rows.close(FlowKey(high: 9, low: 9), bytesIn: 1, bytesOut: 1, now: 40)
        #expect(first && second && !unknown)
        #expect(rows.report[0].bytesOut == 4)
        #expect(rows.report[0].closeNs == 20)
        #expect(rows.report[1].closed == false)
    }

    /// Two rows of one key (the lab's port asked for again by the same flow, which the system does not do): a report
    /// goes to the one still open, and to the first when none is.
    @Test func `of two rows with one key, a report goes to the one that is still open`() {
        var rows = LabRows()
        let flow = Self.labFlow(1)
        rows.add(flow, began: 10)
        _ = rows.close(flow.key, bytesIn: 1, bytesOut: 1, now: 20)
        rows.add(flow, began: 100)
        let open = rows.noteStatistics(flow.key, bytesIn: 5, bytesOut: 6, now: 130)
        _ = rows.close(flow.key, bytesIn: 2, bytesOut: 2, now: 140)
        let closed = rows.noteStatistics(flow.key, bytesIn: 7, bytesOut: 8, now: 150)
        let unknown = rows.noteStatistics(FlowKey(high: 9, low: 9), bytesIn: 1, bytesOut: 1, now: 150)
        #expect(open && closed && !unknown)
        #expect(rows.report.map(\.statistics) == [1, 1])
        #expect(rows.report.map(\.statisticsBytesIn) == [7, 5])
        #expect(rows.report.map(\.firstStatisticsNs) == [140, 30])
        #expect(rows.report.map(\.statisticsAfterClose) == [1, 0])
        #expect(rows.report.map(\.closeNs) == [10, 40])
    }

    @Test func `a time before the flow's start, which the clock does not give, counts as none`() {
        var rows = LabRows()
        let flow = Self.labFlow(1)
        rows.add(flow, began: 100)
        _ = rows.noteStatistics(flow.key, bytesIn: 1, bytesOut: 1, now: 90)
        _ = rows.close(flow.key, bytesIn: 1, bytesOut: 1, now: 80)
        #expect(rows.report[0].lastStatisticsNs == 0)
        #expect(rows.report[0].closeNs == 0)
    }
}
