// SPDX-License-Identifier: Apache-2.0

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
        #expect(state.flows.addresses.loopback == 1)
        #expect(state.flows.ports.dns == 1)
        #expect(state.flows.names.ipLiteral == 1)
        #expect(state.flows.names.lengthUpTo15 == 1)
        #expect(state.newFlowNs.recorded == 1)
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

    @Test func `resetting the counts drops the flows waiting to be identified, so none lands in the next scenario`() {
        var state = FilterState(tableBits: 8, batchCapacity: 8)
        for index in 0 ..< 3 {
            let key = FlowKey(high: UInt64(index), low: 1)
            state.recordNewFlow(Samples.flow(key: key), began: uptimeNanoseconds())
        }
        #expect(state.batch.filled == 3)
        state.resetCounters()
        #expect(state.batch.filled == 0)
        #expect(state.batch.capacity == 8)
        // What the identifier takes next holds none of the flows from before, so no bucket counts one.
        var identification = IdentificationState(batchCapacity: 8, cacheCapacity: 8)
        swap(&state.batch, &identification.spare)
        identification.identifySpare()
        #expect(identification.buckets.allSatisfy { $0.flows == 0 })
        // The table still holds the three, so their closes still match.
        #expect(state.tableStats.entries == 3)
    }

    @Test func `a byte count from the system that is negative counts as zero, and never traps`() {
        let negative = ReportFacts(
            event: .flowClosed, action: .allow, key: nil, inboundByteCount: -1, outboundByteCount: Int.min
        )
        #expect(negative.bytesIn == 0)
        #expect(negative.bytesOut == 0)
        let large = ReportFacts(
            event: .flowClosed, action: .allow, key: nil, inboundByteCount: Int.max, outboundByteCount: 5
        )
        #expect(large.bytesIn == UInt64(Int.max))
        #expect(large.bytesOut == 5)
    }

    @Test func `the identifier puts each flow in the bucket of its app, and notes the process that made it`() {
        var state = FilterState(tableBits: 8, batchCapacity: 8)
        let app = TokenFacts(pid: 100, pidVersion: 1)
        let process = TokenFacts(pid: 200, pidVersion: 1)
        state.recordNewFlow(
            Samples.flow(app: .present(app), process: .present(process)),
            began: uptimeNanoseconds()
        )
        state.recordNewFlow(
            Samples.flow(key: FlowKey(high: 3, low: 3), app: .absent, process: .absent),
            began: uptimeNanoseconds()
        )
        var identification = IdentificationState(batchCapacity: 8, cacheCapacity: 8)
        // The reader's answers, as it would have given them before the pass.
        identification.learnForTest(app, PathClass(bucket: .safari))
        identification.learnForTest(process, PathClass(bucket: .webKit))
        swap(&state.batch, &identification.spare)
        identification.identifySpare()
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

    // MARK: The data callbacks

    /// A flow to the lab's port whose app the flow-time cache knew as curl.
    static func labFlow(key: FlowKey) -> NewFlow {
        var flow = Samples.flow(key: key, port: .lab)
        flow.identity = FlowIdentity(app: .cached(PathClass(bucket: .curl)))
        return flow
    }

    @Test func `the table keeps the bucket the flow-time cache gave a flow, or none when it did not know it`() {
        var state = FilterState(tableBits: 8, batchCapacity: 8)
        let known = FlowKey(high: 1, low: 1)
        let unknown = FlowKey(high: 2, low: 2)
        let noToken = FlowKey(high: 3, low: 3)
        state.recordNewFlow(Self.labFlow(key: known), began: uptimeNanoseconds())
        var missed = Samples.flow(key: unknown, port: .lab)
        missed.identity = FlowIdentity(app: .queued)
        state.recordNewFlow(missed, began: uptimeNanoseconds())
        state.recordNewFlow(Samples.flow(key: noToken, app: .absent, process: .absent), began: uptimeNanoseconds())
        let mode = ModeInForce(mode: .both256KiB, scope: .allFlows)
        for key in [known, unknown, noToken] {
            _ = state.recordData(.outbound, key: key, shown: 10, mode: mode, began: uptimeNanoseconds())
        }
        #expect(state.dataOutboundByBucket.total(.curl) == 10)
        #expect(state.dataOutboundByBucket.total(nil) == 10)
        #expect(state.dataOutboundByBucket.total(.noToken) == 10)
    }

    @Test func `a watched flow's chunks are counted by length, port and bucket, and passed with the mode's peek`() {
        var state = FilterState(tableBits: 8, batchCapacity: 8)
        let key = FlowKey(high: 4, low: 4)
        state.recordNewFlow(Self.labFlow(key: key), began: uptimeNanoseconds(), watched: .outbound(.kib256))
        let mode = ModeInForce(mode: .outbound256KiB, scope: .labPort)
        let out = state.recordData(.outbound, key: key, shown: 1000, mode: mode, began: uptimeNanoseconds())
        let more = state.recordData(.outbound, key: key, shown: 70000, mode: mode, began: uptimeNanoseconds())
        // The mode watches no inbound data, so an inbound chunk is passed with the rest of the flow.
        let back = state.recordData(.inbound, key: key, shown: 30, mode: mode, began: uptimeNanoseconds())
        let done = state.recordData(.outboundComplete, key: key, shown: 0, mode: mode, began: uptimeNanoseconds())
        #expect(out == .passAll(peek: .kib256))
        #expect(more == .passAll(peek: .kib256))
        #expect(back == .allowRest(reporting: .never))
        #expect(done == .allowRest(reporting: .never))
        #expect(state.data.newFlowsWatched == 1)
        #expect(state.data.outboundCalls == 2)
        #expect(state.data.inboundCalls == 1)
        #expect(state.data.outboundCompleteCalls == 1)
        #expect(state.data.passedAll == 2)
        #expect(state.data.allowedRest == 2)
        #expect(state.data.outboundBytes == 71000)
        #expect(state.data.inboundBytes == 30)
        #expect(state.data.largestChunk == 70000)
        #expect(state.data.outboundBytesByPort.lab == 71000)
        #expect(state.data.inboundBytesByPort.lab == 30)
        #expect(state.dataOutboundByBucket.total(.curl) == 71000)
        #expect(state.dataInboundByBucket.total(.curl) == 30)
        #expect(state.dataCallbacks == 4)
        #expect(state.dataCallbackNs.recorded == 4)
        #expect(state.data.flowNotHeld == 0)
    }

    @Test func `a chunk is allowed with the rest of its flow once the mode ends, or when the table does not hold it`() {
        var state = FilterState(tableBits: 8, batchCapacity: 8)
        let key = FlowKey(high: 5, low: 5)
        state.recordNewFlow(Self.labFlow(key: key), began: uptimeNanoseconds(), watched: .outbound(.kib16))
        let ended = state.recordData(.outbound, key: key, shown: 5, mode: .off, began: uptimeNanoseconds())
        let mode = ModeInForce(mode: .both256KiB, scope: .allFlows)
        let unknown = state.recordData(
            .inbound, key: FlowKey(high: 9, low: 9), shown: 7, mode: mode, began: uptimeNanoseconds()
        )
        #expect(ended == .allowRest(reporting: .never))
        #expect(unknown == .allowRest(reporting: .never))
        #expect(state.data.flowNotHeld == 1)
        #expect(state.data.inboundBytes == 7)
        #expect(state.data.inboundBytesByPort == PortClassCounts())
        #expect(state.dataInboundByBucket.record.allSatisfy { $0 == 0 })
        #expect(state.data.allowedRest == 2)
    }

    @Test func `resetting the counts clears the data callbacks' counts too`() {
        var state = FilterState(tableBits: 8, batchCapacity: 8)
        let key = FlowKey(high: 6, low: 6)
        state.recordNewFlow(Self.labFlow(key: key), began: uptimeNanoseconds(), watched: .outbound(.kib16))
        let mode = ModeInForce(mode: .outbound16KiB, scope: .labPort)
        _ = state.recordData(.outbound, key: key, shown: 9, mode: mode, began: uptimeNanoseconds())
        state.resetCounters()
        #expect(state.data == DataCallbackStats())
        #expect(state.dataCallbacks == 0)
        #expect(state.dataCallbackNs.recorded == 0)
        #expect(state.dataOutboundByBucket.record.allSatisfy { $0 == 0 })
        // The table still holds the flow, so its next chunk is still counted by its port.
        _ = state.recordData(.outbound, key: key, shown: 3, mode: mode, began: uptimeNanoseconds())
        #expect(state.data.outboundBytesByPort.lab == 3)
    }

    @Test func `the counts by bucket keep each bucket in its own slot, in the order of the buckets`() {
        #expect(PathBucket.allCases.count < BucketTotals.slots)
        var slots = Set<Int>()
        for bucket in PathBucket.allCases {
            #expect(BucketTotals.slot(bucket) == bucket.index, "\(bucket)")
            slots.insert(BucketTotals.slot(bucket))
        }
        #expect(slots.count == PathBucket.allCases.count)
        #expect(BucketTotals.slot(nil) == BucketTotals.slots - 1)
        var totals = BucketTotals()
        for bucket in PathBucket.allCases {
            totals.add(bucket, UInt64(bucket.index + 1))
        }
        totals.add(nil, 99)
        #expect(totals.record == PathBucket.allCases.map { UInt64($0.index + 1) } + [99])
    }
}
