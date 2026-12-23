// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import S1Shared

/// Filled values for the tests: every optional set and every array non-empty, so that a walk over them sees every
/// field a report can hold.
enum Samples {
    static func clock(_ seed: Int64) -> ClockReading {
        ClockReading(wallMs: 1_800_000_000_000 + seed, continuousNs: UInt64(seed) * 7, uptimeNs: UInt64(seed) * 5)
    }

    static var snapshot: FilterSnapshot {
        var buckets = BucketCounters(bucket: .safari)
        buckets.flows = 3
        var snapshot = FilterSnapshot()
        snapshot.osVersion = OSVersionRecord(major: 27, minor: 2, patch: 1)
        snapshot.build = BuildStamp(date: 20_261_211, time: 101_530)
        snapshot.taken = clock(3)
        snapshot.extensionStarted = clock(1)
        snapshot.firstFlow = clock(2)
        snapshot.scenario = .safari
        snapshot.settings = .loopbackRules
        snapshot.peerCheck = .required
        snapshot.buckets = [buckets]
        var histogram = Log2Histogram()
        histogram.record(900)
        snapshot.newFlowNs = histogram.record
        snapshot.newFlowWithMissNs = histogram.record
        snapshot.pathReadNs = histogram.record
        snapshot.flowToReadNs = histogram.record
        snapshot.dataCallbackNs = histogram.record
        snapshot.reportNs = histogram.record
        snapshot.closedWithoutBytesAgeNs = histogram.record
        snapshot.extensionPID = 321
        snapshot.dataMode = .outbound256KiB
        snapshot.dataScope = .allFlows
        snapshot.sandbox = [SandboxProbeResult(location: .appGroup)]
        snapshot.labFlows = [
            LabFlowRow(family: .ipv6, transport: .tcp, direction: .outbound, closed: true, bytesIn: 9, bytesOut: 8),
        ]
        snapshot.chromePrograms = ProgramNamesRecord(
            named: [ProgramCount(name: ObservedName(Array("Example Helper".utf8)), nameCut: false, flows: 2)],
            flowsNotNamed: 1
        )
        return snapshot
    }

    static var hostReport: HostReport {
        HostReport(
            osVersion: OSVersionRecord(major: 27, minor: 2, patch: 1),
            hostBuild: BuildStamp(date: 20_261_211, time: 101_530),
            saved: clock(9),
            events: [HostEvent(kind: .activationFailed, time: clock(4), domain: .systemExtension, code: 8)],
            snapshots: [snapshot]
        )
    }

    /// A flow with the given facts, and plain values for the rest.
    static func flow(
        key: FlowKey = FlowKey(high: 1, low: 2),
        direction: Direction = .outbound,
        transport: Transport = .tcp,
        app: TokenRead = .present(TokenFacts(pid: 100, pidVersion: 1)),
        process: TokenRead = .present(TokenFacts(pid: 100, pidVersion: 1)),
        address: AddressClass = .publicNetwork,
        port: PortClass = .https,
        hostname: HostnameFacts = HostnameFacts(shape: .name, length: .upTo15, lab: .none)
    ) -> NewFlow {
        NewFlow(
            key: key,
            isSocket: true,
            direction: direction,
            family: .ipv4,
            transport: transport,
            appToken: app,
            processToken: process,
            address: address,
            port: port,
            hostname: hostname
        )
    }
}

extension FilterState {
    /// Counts a data callback's call as the filter does, for a chunk of `shown` bytes that is never read: a test that
    /// reads a chunk's bytes gives them to `recordData(_:key:shown:mode:began:firstBytes:)` itself.
    mutating func recordData(
        _ callback: DataCallback, key: FlowKey, shown: Int, mode: ModeInForce, began: UInt64
    ) -> DataStep {
        recordData(callback, key: key, shown: shown, mode: mode, began: began) {
            FirstChunk.of(Data(count: shown))
        }
    }

    /// Counts a report as the filter does, begun now: a test of times gives the moment itself.
    mutating func recordReport(_ report: ReportFacts) {
        recordReport(report, began: uptimeNanoseconds())
    }
}

/// A seeded generator, so that a failing random test can be run again exactly (SplitMix64).
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}
