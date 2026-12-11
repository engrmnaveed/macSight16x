// SPDX-License-Identifier: Apache-2.0

import Darwin
@testable import S1Shared
import Testing

/// The hot path's counts, the table's matching of closes, and the bounds on what it keeps.
struct FilterStateTests {
    @Test func `a new flow is counted by each of its facts`() {
        var state = FilterState(tableBits: 8, batchCapacity: 8)
        let flow = Samples.flow(
            direction: .inbound,
            transport: .udp,
            app: .present(TokenFacts(pid: 10, pidVersion: 1)),
            process: .present(TokenFacts(pid: 11, pidVersion: 1)),
            start: .failed(errno: EPERM),
            address: .loopback,
            port: .dns,
            hostname: HostnameFacts(shape: .ipLiteral, length: .upTo15, lab: .none)
        )
        state.recordNewFlow(flow, began: uptimeNanoseconds())
        #expect(state.flows.flows == 1)
        #expect(state.flows.inbound == 1)
        #expect(state.flows.udp == 1)
        #expect(state.flows.appToken == 1)
        #expect(state.flows.processToken == 1)
        #expect(state.flows.pidsDiffer == 1)
        #expect(state.flows.startDenied == 1)
        #expect(state.flows.addresses.loopback == 1)
        #expect(state.flows.ports.dns == 1)
        #expect(state.flows.names.ipLiteral == 1)
        #expect(state.flows.names.lengthUpTo15 == 1)
        #expect(state.newFlowNs.recorded == 1)
        #expect(state.startReadNs.recorded == 1)
        #expect(state.firstFlow != nil)
        #expect(state.batch.filled == 1)
        #expect(state.tableStats.entries == 1)
    }

    @Test func `a close is matched to its flow, and its bytes go to the flow's port class`() {
        var state = FilterState(tableBits: 8, batchCapacity: 8)
        let key = FlowKey(high: 5, low: 6)
        state.recordNewFlow(Samples.flow(key: key, port: .lab), began: uptimeNanoseconds())
        state.recordReport(ReportFacts(event: .newFlow, action: .allow, key: key, bytesIn: 0, bytesOut: 0))
        state.recordReport(ReportFacts(event: .flowClosed, action: .allow, key: key, bytesIn: 300, bytesOut: 40))
        state.recordReport(ReportFacts(
            event: .flowClosed, action: .allow, key: FlowKey(high: 9, low: 9), bytesIn: 0, bytesOut: 0
        ))
        state.recordReport(ReportFacts(event: .statistics, action: .other, key: nil, bytesIn: 0, bytesOut: 0))
        #expect(state.reports.newFlow == 1)
        #expect(state.reports.flowClosed == 2)
        #expect(state.reports.closedMatched == 1)
        #expect(state.reports.closedUnmatched == 1)
        #expect(state.reports.closedWithBytes == 1)
        #expect(state.reports.closedWithoutBytes == 1)
        #expect(state.reports.bytesInByPort.lab == 300)
        #expect(state.reports.bytesOutByPort.lab == 40)
        #expect(state.reports.bytesIn == 300)
        #expect(state.reports.actionOther == 1)
        #expect(state.reports.withoutFlow == 1)
        #expect(state.tableStats.entries == 0)
        #expect(state.tableStats.removed == 1)
    }

    @Test func `a full batch and a full table are counted, and nothing grows`() {
        var state = FilterState(tableBits: 4, batchCapacity: 4)
        var generator = SeededGenerator(seed: 21)
        for _ in 0 ..< 100 {
            let key = FlowKey(high: generator.next(), low: generator.next())
            state.recordNewFlow(Samples.flow(key: key), began: uptimeNanoseconds())
        }
        #expect(state.flows.flows == 100)
        #expect(state.batch.filled == 4)
        #expect(state.batch.capacity == 4)
        #expect(state.flows.batchFull == 96)
        #expect(state.tableStats.capacity == 16)
        #expect(state.tableStats.entries + state.tableStats.full == 100)
    }

    @Test func `resetting the counts keeps the flows the table holds`() {
        var state = FilterState(tableBits: 8, batchCapacity: 8)
        let key = FlowKey(high: 1, low: 1)
        state.recordNewFlow(Samples.flow(key: key), began: uptimeNanoseconds())
        state.resetCounters()
        #expect(state.flows == FlowCounters())
        #expect(state.newFlowNs.recorded == 0)
        #expect(state.counterResets == 1)
        state.recordReport(ReportFacts(event: .flowClosed, action: .allow, key: key, bytesIn: 1, bytesOut: 1))
        #expect(state.reports.closedMatched == 1)
    }

    @Test func `the identifier puts each flow in the bucket of its app, and notes the process that made it`() {
        var state = FilterState(tableBits: 8, batchCapacity: 8)
        let start = ProcessStart(seconds: 10, microseconds: 20, parent: 1)
        state.recordNewFlow(
            Samples.flow(
                app: .present(TokenFacts(pid: 100, pidVersion: 1)),
                process: .present(TokenFacts(pid: 200, pidVersion: 1)),
                start: .read(start)
            ),
            began: uptimeNanoseconds()
        )
        state.recordNewFlow(
            Samples.flow(key: FlowKey(high: 3, low: 3), app: .absent, process: .absent, start: nil),
            began: uptimeNanoseconds()
        )
        let reader = FakeReader()
        reader.starts[100] = .read(start)
        reader.paths[100] = .bucket(.safari)
        reader.paths[200] = .bucket(.webKit)
        var identification = IdentificationState(batchCapacity: 8, cacheCapacity: 8)
        swap(&state.batch, &identification.spare)
        identification.identifySpare(reader: reader)
        let safari = identification.buckets[PathBucket.safari.index]
        #expect(safari.flows == 1)
        #expect(safari.pidsDiffer == 1)
        #expect(safari.viaProcessBucket[PathBucket.webKit.index] == 1)
        #expect(safari.outboundTCPWithName == 1)
        #expect(identification.buckets[PathBucket.noToken.index].flows == 1)
        #expect(identification.spare.filled == 0)
        #expect(state.batch.filled == 0)
        #expect(state.batch.capacity == 8)
    }
}
