// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import S1Shared
import Testing

/// What sits between a data callback and its answer for the first-bytes mode and the DNS counts (piece E2): a chunk's
/// bytes are read only for the first outbound chunk of a flow the first-bytes mode watched, once, and that chunk is
/// answered by allowing the rest of the flow; a DNS flow's chunks are counted by length, and no byte of them is read.
/// Every test here drives `DataCallbacks.record`, the lines the provider's data callbacks run.
struct DataModeCountsTests {
    static let first = ModeInForce(mode: .firstBytes, scope: .allFlows)
    static let both = ModeInForce(mode: .both256KiB, scope: .allFlows)
    static let hello = Data(FirstChunkTests.header(length: 4) + [1, 2, 3, 4])

    /// A TCP flow to port 443 whose app the flow-time cache knew as Safari.
    static func tlsFlow(_ key: FlowKey) -> NewFlow {
        var flow = Samples.flow(key: key, transport: .tcp, port: .https)
        flow.identity = FlowIdentity(app: .cached(PathClass(bucket: .safari)))
        return flow
    }

    /// A TCP flow to the lab's port, as `s1-lab` makes it, whose app the flow-time cache knew as Safari.
    static func labFlow(_ key: FlowKey) -> NewFlow {
        var flow = tlsFlow(key)
        flow.port = .lab
        return flow
    }

    /// A flow to a port of a class, with the bucket the flow-time cache gave it.
    struct Made {
        let key: FlowKey
        let port: PortClass
        let bucket: PathBucket?
    }

    @Test func `the first outbound chunk of a flow watched for it is read once, counted, and the rest allowed`() {
        let recorder = DataCallbackHarness()
        let key = FlowKey(high: 1, low: 1)
        let plan = WatchRule.verdict(for: Self.tlsFlow(key), in: Self.first)
        #expect(plan == .watchData(.firstOutboundChunk(.kib16), reporting: .never))
        recorder.recordNewFlow(Self.tlsFlow(key), watched: .firstOutboundChunk(.kib16))
        let step = recorder.record(.outbound, key: key, chunk: Self.hello, mode: Self.first)
        #expect(step == .allowRest(reporting: .never))
        #expect(recorder.reads == 1)
        // A second outbound chunk, if the system shows one, is not the first: not read, not counted, let go.
        let again = recorder.record(.outbound, key: key, chunk: Self.hello, mode: Self.first)
        #expect(again == .allowRest(reporting: .never))
        #expect(recorder.reads == 1)
        let state = recorder.state
        let safari = state.firstChunks.counts(.safari)
        #expect(safari.flowsWatched == 1)
        #expect(safari.firstChunks == 1)
        #expect(safari.handshakes == 1)
        #expect(safari.wholeRecord == 1)
        #expect(safari.recordLength.largest == 4)
        #expect(safari.chunkLength.largest == 9)
        #expect(state.data.newFlowsWatched == 1)
        #expect(state.data.outboundBytes == 18)
        #expect(state.data.allowedRest == 2)
        #expect(state.data.passedAll == 0)
    }

    @Test func `the mode marks the lab's TCP flows with labPort, and those and port 443's with allFlows, alone`() {
        // A request of the lab's `rr`: 64 bytes that are not a TLS record.
        let request = Data(repeating: 0x61, count: 64)
        for scope in DataScope.allCases {
            let mode = ModeInForce(mode: .firstBytes, scope: scope)
            for port in PortClass.allCases {
                for transport in Transport.allCases {
                    let recorder = DataCallbackHarness()
                    var flow = Samples.flow(key: FlowKey(high: 7, low: 7), transport: transport, port: port)
                    flow.identity = FlowIdentity(app: .cached(PathClass(bucket: .other)))
                    var plan: PeekPlan?
                    if case let .watchData(watched, _) = WatchRule.verdict(for: flow, in: mode) {
                        plan = watched
                    }
                    recorder.recordNewFlow(flow, watched: plan)
                    let step = recorder.record(.outbound, key: flow.key, chunk: request, mode: mode)
                    let again = recorder.record(.outbound, key: flow.key, chunk: request, mode: mode)
                    let lab = port == .lab && transport == .tcp
                    let https = port == .https && transport == .tcp && scope == .allFlows
                    let named = "\(scope) \(port) \(transport)"
                    #expect(step == .allowRest(reporting: .never) && again == .allowRest(reporting: .never), "\(named)")
                    #expect(recorder.reads == (lab || https ? 1 : 0), "\(named)")
                    let counts = recorder.state.firstChunks.counts(.other)
                    #expect(counts.flowsWatched == (lab || https ? 1 : 0), "\(named)")
                    #expect(counts.firstChunks == (lab || https ? 1 : 0), "\(named)")
                    // The lab's request is counted as it reads: a first chunk of 64 bytes, not a TLS handshake.
                    #expect(counts.handshakes == 0, "\(named)")
                    #expect(counts.chunkLength.largest == (lab || https ? 64 : 0), "\(named)")
                }
            }
        }
    }

    @Test func `a flow's first chunk is let go whatever mode is in force when it comes`() {
        for mode in DataMode.allCases {
            for scope in DataScope.allCases {
                let recorder = DataCallbackHarness()
                let key = FlowKey(high: 2, low: 2)
                recorder.recordNewFlow(Self.tlsFlow(key), watched: .firstOutboundChunk(.kib16))
                let inForce = ModeInForce(mode: mode, scope: scope)
                let step = recorder.record(.outbound, key: key, chunk: Self.hello, mode: inForce)
                // The rate the answer carries is the one of the mode in force then, and none outside its scope.
                let rate = scope.admits(.https) ? StatisticsModesTests.asked(by: mode).withTheRest : .never
                #expect(step == .allowRest(reporting: rate), "\(mode) \(scope)")
                #expect(recorder.reads == 1, "\(mode) \(scope)")
            }
        }
    }

    @Test func `no byte is read of a flow not watched for its first chunk, in any mode, either way`() {
        let plans: [PeekPlan?] = [nil, .outbound(.kib16), .outbound(.mib1), .both(.kib256)]
        for plan in plans {
            for port in PortClass.allCases {
                for mode in DataMode.allCases {
                    let recorder = DataCallbackHarness()
                    let key = FlowKey(high: 3, low: 3)
                    recorder.recordNewFlow(Samples.flow(key: key, port: port), watched: plan)
                    let inForce = ModeInForce(mode: mode, scope: .allFlows)
                    for callback in DataCallback.allCases {
                        let chunk = callback == .inbound || callback == .outbound ? Self.hello : Data()
                        _ = recorder.record(callback, key: key, chunk: chunk, mode: inForce)
                    }
                    #expect(recorder.reads == 0, "\(String(describing: plan)) \(port) \(mode)")
                    #expect(recorder.state.firstChunks.report.allSatisfy { $0.firstChunks == 0 })
                }
            }
        }
        // Nor of a flow the table does not hold.
        let recorder = DataCallbackHarness()
        _ = recorder.record(.outbound, key: FlowKey(high: 9, low: 9), chunk: Self.hello, mode: Self.first)
        #expect(recorder.reads == 0)
    }

    /// The two kinds of flow the first-bytes mode takes: to port 443, and to the lab's port, where the mode is tried
    /// first.
    @Test(arguments: [PortClass.https, .lab], DataScope.allCases)
    func `a flow watched for its first chunk shows no inbound chunk read, and its first counts once`(
        port: PortClass, scope: DataScope
    ) {
        let recorder = DataCallbackHarness()
        let key = FlowKey(high: 4, low: 4)
        let mode = ModeInForce(mode: .firstBytes, scope: scope)
        let flow = port == .lab ? Self.labFlow(key) : Self.tlsFlow(key)
        #expect(flow.port == port)
        recorder.recordNewFlow(flow, watched: .firstOutboundChunk(.kib16))
        // The plan watches no inbound data, but were a chunk shown, before the first outbound chunk or after it, it is
        // not read and the rest is let go.
        let back = recorder.record(.inbound, key: key, chunk: Self.hello, mode: mode)
        #expect(back == .allowRest(reporting: .never))
        #expect(recorder.reads == 0)
        _ = recorder.record(.outbound, key: key, chunk: Self.hello, mode: mode)
        #expect(recorder.reads == 1)
        let later = recorder.record(.inbound, key: key, chunk: Self.hello, mode: mode)
        #expect(later == .allowRest(reporting: .never))
        #expect(recorder.reads == 1)
        // The table's mark is taken: the flow's entry is kept for its close, without the mark.
        #expect(recorder.state.tableStats.entries == 1)
        recorder.change {
            $0.recordReport(ReportFacts(event: .flowClosed, action: .allow, key: key, bytesIn: 1, bytesOut: 9))
        }
        #expect(recorder.state.reports.closedMatched == 1)
    }

    @Test func `the table takes a flow's first-chunk mark once, and keeps everything else`() {
        var table = FlowTable(bits: 4)
        let key = FlowKey(high: 5, low: 5)
        let entry = FlowTable.Entry(port: .https, transport: .tcp, bucket: .chrome, firstChunk: true)
        let inserted = table.insert(key, entry)
        let looked = table.entry(for: key, takingFirstChunk: false)
        #expect(inserted == .inserted)
        #expect(looked == entry)
        #expect(table.entry(for: key)?.firstChunk == true)
        let firstTake = table.entry(for: key, takingFirstChunk: true)
        let secondTake = table.entry(for: key, takingFirstChunk: true)
        var taken = entry
        taken.firstChunk = false
        #expect(firstTake == entry)
        #expect(secondTake == taken)
        #expect(table.entry(for: key) == taken)
        let missing = table.entry(for: FlowKey(high: 6, low: 6), takingFirstChunk: true)
        let removed = table.remove(key)
        #expect(missing == nil)
        #expect(removed == taken)
    }

    @Test func `the inbound chunks of flows to port 53 and 853 are counted by bucket and length, no byte read`() {
        let recorder = DataCallbackHarness()
        let resolver = TokenFacts(pid: 50, pidVersion: 1)
        let flows = [
            Made(key: FlowKey(high: 1, low: 0), port: .dns, bucket: .mDNSResponder),
            Made(key: FlowKey(high: 2, low: 0), port: .dnsOverTLS, bucket: .mDNSResponder),
            Made(key: FlowKey(high: 3, low: 0), port: .dns, bucket: nil),
            Made(key: FlowKey(high: 4, low: 0), port: .https, bucket: .mDNSResponder),
        ]
        for flow in flows {
            var made = Samples.flow(key: flow.key, transport: .udp, app: .present(resolver), port: flow.port)
            made.identity = FlowIdentity(app: flow.bucket.map { .cached(PathClass(bucket: $0)) } ?? .queued)
            recorder.recordNewFlow(made, watched: .both(.kib256))
        }
        for (index, flow) in flows.enumerated() {
            let chunk = Data(count: 100 + index)
            let step = recorder.record(.inbound, key: flow.key, chunk: chunk, mode: Self.both)
            #expect(step == .passAll(peek: .kib256))
            // An outbound chunk of the same flow is not counted as DNS inbound data.
            _ = recorder.record(.outbound, key: flow.key, chunk: chunk, mode: Self.both)
        }
        #expect(recorder.reads == 0)
        let dns = recorder.state.dnsInbound
        #expect(dns.dnsCalls.total(.mDNSResponder) == 1)
        #expect(dns.dnsBytes.total(.mDNSResponder) == 100)
        #expect(dns.dnsOverTLSCalls.total(.mDNSResponder) == 1)
        #expect(dns.dnsOverTLSBytes.total(.mDNSResponder) == 101)
        #expect(dns.dnsCalls.total(nil) == 1)
        #expect(dns.dnsBytes.total(nil) == 102)
        let report = dns.report
        #expect(report.count == PathBucket.allCases.count + 1)
        #expect(report.reduce(0) { $0 + $1.dnsCalls + $1.dnsOverTLSCalls } == 3)
        #expect(report.reduce(0) { $0 + $1.dnsBytes + $1.dnsOverTLSBytes } == 303)
        recorder.change { $0.resetCounters() }
        #expect(recorder.state.dnsInbound.report.allSatisfy { $0 == DNSInboundRecord() })
        let empty = FirstBytesRecord(chunkLength: .zero, recordLength: .zero)
        #expect(recorder.state.firstChunks.report.allSatisfy { $0 == empty })
    }
}

extension ByteLengthRecord {
    /// An empty histogram as a report holds it.
    static var zero: ByteLengthRecord {
        ByteLengthHistogram().report
    }
}
