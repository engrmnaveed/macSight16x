// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import S1Shared
import Testing

/// The statistics modes (piece E3): how often each mode asks the system to report a flow while it is open, with which
/// of the filter's verdicts, and for which flows; and that no verdict asks once the mode has ended.
struct StatisticsModesTests {
    /// The rate a mode asks for with a new flow's verdict, and with the answer that allows the rest of a flow. An
    /// exhaustive switch with no default: a new mode does not compile until it is given both.
    static func asked(by mode: DataMode) -> (atStart: ReportRate, withTheRest: ReportRate) {
        switch mode {
        case .off, .allowOutright, .outbound16KiB, .outbound256KiB, .outbound1MiB, .both256KiB, .firstBytes:
            (.never, .never)
        case .statisticsLow: (.low, .never)
        case .statisticsMedium: (.medium, .never)
        case .statisticsHigh: (.high, .never)
        case .firstBytesStatistics: (.medium, .medium)
        case .firstBytesStatisticsAtStart: (.medium, .never)
        }
    }

    /// The rate a verdict carries, whichever verdict it is.
    static func rate(of verdict: WatchVerdict) -> ReportRate {
        switch verdict {
        case let .allow(rate): rate
        case let .watchData(_, rate): rate
        }
    }

    @Test func `a mode asks at its rate for every flow in its scope, of any port and transport, and for no other`() {
        for mode in DataMode.allCases {
            for scope in DataScope.allCases {
                let inForce = ModeInForce(mode: mode, scope: scope)
                for port in PortClass.allCases {
                    let wanted = scope.admits(port) ? Self.asked(by: mode) : (.never, .never)
                    for transport in Transport.allCases {
                        let flow = Samples.flow(transport: transport, port: port)
                        let verdict = WatchRule.verdict(for: flow, in: inForce)
                        #expect(Self.rate(of: verdict) == wanted.0, "\(mode) \(scope) \(port) \(transport)")
                    }
                    #expect(inForce.restRate(for: port) == wanted.1, "\(mode) \(scope) \(port)")
                }
                // A flow the table does not hold has no known port, so nothing says that it is in the scope.
                #expect(inForce.restRate(for: nil) == .never, "\(mode) \(scope)")
            }
        }
    }

    @Test func `the three statistics modes ask for no data, and the other two watch what the first-bytes mode does`() {
        for scope in DataScope.allCases {
            let first = ModeInForce(mode: .firstBytes, scope: scope)
            for port in PortClass.allCases {
                for transport in Transport.allCases {
                    for mode in [DataMode.statisticsLow, .statisticsMedium, .statisticsHigh] {
                        let plan = ModeInForce(mode: mode, scope: scope).plan(for: port, transport: transport)
                        #expect(plan == nil, "\(mode) \(scope) \(port) \(transport)")
                    }
                    for mode in [DataMode.firstBytesStatistics, .firstBytesStatisticsAtStart] {
                        let plan = ModeInForce(mode: mode, scope: scope).plan(for: port, transport: transport)
                        let same = first.plan(for: port, transport: transport)
                        #expect(plan == same, "\(mode) \(scope) \(port) \(transport)")
                    }
                }
            }
        }
    }

    @Test func `a mode that has ended asks for nothing, with a new flow's verdict or with the rest of one`() {
        for mode in DataMode.allCases {
            var state = ModeState()
            let set = state.set(mode, scope: .allFlows, now: 1000)
            #expect(set)
            for now in [UInt64(999), 1000 + ModeState.lifetimeNs, UInt64.max] {
                let inForce = state.current(now: now)
                let verdict = WatchRule.verdict(for: Samples.flow(port: .lab), in: inForce)
                #expect(verdict == .allow(reporting: .never), "\(mode) at \(now)")
                #expect(inForce.restRate(for: .lab) == .never, "\(mode) at \(now)")
            }
        }
    }

    @Test func `the answer that carries no rate is every one that passes a chunk with the next bytes asked for`() {
        for peek in PeekSize.allCases {
            #expect(DataStep.passAll(peek: peek).rate == .never)
        }
        for rate in ReportRate.allCases {
            #expect(DataStep.allowRest(reporting: rate).rate == rate)
        }
    }

    // MARK: Through the data callbacks' body

    /// The step each callback gives a flow the first-bytes modes watched, in each mode and scope, and in none.
    @Test(arguments: [PortClass.https, .lab])
    func `the answer that allows the rest carries the rate of the mode in force then, in its scope`(port: PortClass) {
        for mode in DataMode.allCases {
            for scope in DataScope.allCases {
                let rate = scope.admits(port) ? Self.asked(by: mode).withTheRest : .never
                let inForce = ModeInForce(mode: mode, scope: scope)
                // The first outbound chunk of a flow watched for it, and each complete callback.
                for callback in [DataCallback.outbound, .outboundComplete, .inboundComplete] {
                    let callbacks = DataCallbackHarness()
                    var flow = DataModeCountsTests.tlsFlow(FlowKey(high: 1, low: 1))
                    flow.port = port
                    callbacks.recordNewFlow(flow, watched: .firstOutboundChunk(.kib16))
                    let chunk = callback == .outbound ? DataModeCountsTests.hello : Data()
                    let step = callbacks.record(callback, key: flow.key, chunk: chunk, mode: inForce)
                    #expect(step == .allowRest(reporting: rate), "\(mode) \(scope) \(callback)")
                    let after = callbacks.record(callback, key: flow.key, chunk: chunk, mode: nil)
                    #expect(after == .allowRest(reporting: .never), "\(mode) \(scope) \(callback)")
                    // A flow the table does not hold is let go with nothing asked for.
                    let unknown = callbacks.record(callback, key: FlowKey(high: 9, low: 9), chunk: chunk, mode: inForce)
                    #expect(unknown == .allowRest(reporting: .never), "\(mode) \(scope) \(callback)")
                }
            }
        }
    }

    @Test func `a complete callback leaves the first-chunk mark where it is`() {
        let callbacks = DataCallbackHarness()
        let key = FlowKey(high: 1, low: 1)
        let mode = ModeInForce(mode: .firstBytesStatistics, scope: .allFlows)
        callbacks.recordNewFlow(DataModeCountsTests.tlsFlow(key), watched: .firstOutboundChunk(.kib16))
        _ = callbacks.record(.inboundComplete, key: key, chunk: Data(), mode: mode)
        #expect(callbacks.reads == 0)
        let step = callbacks.record(.outbound, key: key, chunk: DataModeCountsTests.hello, mode: mode)
        #expect(step == .allowRest(reporting: .medium))
        #expect(callbacks.reads == 1)
    }

    /// How a flow whose first chunk was watched was asked about: the mode in force at that chunk, the rate its new-flow
    /// verdict asked for, and whether either of the two asked for reports.
    struct Asking: Sendable {
        var mode: DataMode
        var atStart: ReportRate
        var asked: Bool
    }

    /// The mark an answer leaves in the flow table: a statistics report of a flow whose verdicts asked for none is
    /// counted as one nobody asked for.
    @Test(arguments: [
        Asking(mode: .firstBytes, atStart: .never, asked: false),
        Asking(mode: .firstBytesStatistics, atStart: .never, asked: true),
        Asking(mode: .firstBytesStatisticsAtStart, atStart: .medium, asked: true),
        Asking(mode: .firstBytesStatisticsAtStart, atStart: .never, asked: false),
        Asking(mode: .off, atStart: .high, asked: true),
    ])
    func `a flow asked with either verdict is marked as asked, and one asked with neither is not`(row: Asking) {
        let key = FlowKey(high: 1, low: 1)
        let callbacks = DataCallbackHarness()
        let flow = DataModeCountsTests.tlsFlow(key)
        callbacks.recordNewFlow(flow, watched: .firstOutboundChunk(.kib16), reporting: row.atStart)
        let mode = ModeInForce(mode: row.mode, scope: .allFlows)
        _ = callbacks.record(.outbound, key: key, chunk: DataModeCountsTests.hello, mode: mode)
        let statistics = ReportFacts(event: .statistics, action: .allow, key: key, bytesIn: 1, bytesOut: 1)
        callbacks.change { $0.recordReport(statistics) }
        #expect(callbacks.state.reports.statistics == 1)
        #expect(callbacks.state.reports.statisticsNotAsked == (row.asked ? 0 : 1))
    }
}
