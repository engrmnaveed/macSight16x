// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import S1Shared
import Testing

/// The fields format 4 adds to a report (piece E2), held to the schema's walk as `ReportSchemaTests` holds the rest:
/// numbers and fixed cases, and observed text only as a program name of the `chrome` bucket, in its one place.
struct ReportFormat4Tests {
    @Test func `the format is 4, so that a host and a filter of format 3 do not read each other`() {
        #expect(ReportFormat.version == 4)
        #expect(FilterSnapshot().format == 4)
        #expect(HostReport().format == 4)
    }

    @Test func `the walk catches a program name anywhere but its one place`() {
        struct Elsewhere: ReportRecord {
            var count = 1
            var name = ObservedName(Array("Example".utf8))
        }
        struct Nested: ReportRecord {
            var chromePrograms = Elsewhere()
        }
        struct Placed: ReportRecord {
            var chromePrograms: ProgramNamesRecord
        }
        struct LookAlike: ReportRecord {
            var inner: Placed
        }
        struct Reports: ReportRecord {
            var snapshots: [LookAlike]
        }
        let problems = SchemaWalker.problems(in: Elsewhere(), named: "FilterSnapshot")
        #expect(problems.count == 1, "\(problems)")
        #expect(problems.contains { $0.hasPrefix("FilterSnapshot.name ") })
        // Under a field of the same name but not in the list of named programs, it is still refused.
        #expect(SchemaWalker.problems(in: Nested(), named: "FilterSnapshot").count == 1)
        // In its place, at a snapshot's top level, it passes the walk.
        let record = ProgramNamesRecord(named: [ProgramCount(name: ObservedName(Array("A b".utf8)), nameCut: false)])
        let placed = Placed(chromePrograms: record)
        #expect(SchemaWalker.problems(in: placed, named: "FilterSnapshot").isEmpty)
        // The same record under any other root, or nested one level deeper, is a look-alike, and is refused.
        #expect(SchemaWalker.problems(in: placed, named: "Placed").count == 1)
        let nested = SchemaWalker.problems(in: LookAlike(inner: placed), named: "FilterSnapshot")
        #expect(nested == ["FilterSnapshot.inner.chromePrograms.named[0].name is observed text outside its one place"])
        let inReports = SchemaWalker.problems(in: Reports(snapshots: [LookAlike(inner: placed)]), named: "HostReport")
        #expect(inReports.count == 1, "\(inReports)")
        #expect(SchemaWalker.isObservedNamePlace("HostReport.snapshots[3].chromePrograms.named[15].name"))
        #expect(!SchemaWalker.isObservedNamePlace("HostReport.snapshots[3].x.chromePrograms.named[15].name"))
        #expect(!SchemaWalker.isObservedNamePlace("X.FilterSnapshot.chromePrograms.named[0].name"))
        #expect(!SchemaWalker.isObservedNamePlace("FilterSnapshot.chromePrograms.named[0].name.more"))
    }

    @Test func `the first-bytes, DNS, lab-row and program fields, filled from working states, pass the walk`() {
        var state = FilterState(tableBits: 8, batchCapacity: 64)
        let tls = Samples.flow(key: FlowKey(high: 1, low: 1), port: .https)
        state.recordNewFlow(tls, began: uptimeNanoseconds(), watched: .firstOutboundChunk(.kib16))
        let first = ModeInForce(mode: .firstBytes, scope: .allFlows)
        _ = state.recordData(.outbound, key: tls.key, shown: 9, mode: first, began: uptimeNanoseconds()) {
            FirstChunk.of(Data([0x16, 3, 1, 0, 4, 1, 2, 3, 4]))
        }
        let dns = Samples.flow(key: FlowKey(high: 2, low: 2), transport: .udp, port: .dns)
        state.recordNewFlow(dns, began: uptimeNanoseconds(), watched: .both(.kib256))
        let both = ModeInForce(mode: .both256KiB, scope: .allFlows)
        _ = state.recordData(.inbound, key: dns.key, shown: 80, mode: both, began: uptimeNanoseconds())
        state.recordNewFlow(Samples.flow(key: FlowKey(high: 3, low: 3), port: .lab), began: uptimeNanoseconds())
        var identification = IdentificationState(batchCapacity: 64, cacheCapacity: 8)
        let chrome = TokenFacts(pid: 300, pidVersion: 1)
        identification.learnForTest(chrome, PathClass(bucket: .chrome), program: ProgramNamesTests.name("Helper"))
        state.recordNewFlow(Samples.flow(key: FlowKey(high: 4, low: 4), app: .present(chrome)), began: 0)
        swap(&state.batch, &identification.spare)
        identification.identifySpare()
        var snapshot = Samples.snapshot
        snapshot.fill(from: HotCounts(state))
        snapshot.fill(from: identification)
        #expect(snapshot.firstBytes.count == PathBucket.allCases.count + 1)
        #expect(snapshot.firstBytes.reduce(0) { $0 + $1.wholeRecord } == 1)
        // The flow-time cache did not know the flow's process: it is counted in the last record.
        #expect(snapshot.firstBytes.last?.flowsWatched == 1)
        #expect(snapshot.dnsInboundByBucket.count == PathBucket.allCases.count + 1)
        #expect(snapshot.dnsInboundByBucket.reduce(0) { $0 + $1.dnsBytes } == 80)
        #expect(snapshot.labFlows.count == 1)
        #expect(snapshot.chromePrograms.named.map(\.name.text) == ["Helper"])
        #expect(snapshot.chromePrograms.named.first?.flows == 1)
        #expect(snapshot.buckets[PathBucket.notIdentified.index].udpPorts.dns == 1)
        let problems = SchemaWalker.problems(in: snapshot, named: "FilterSnapshot")
        #expect(problems.isEmpty, "\(problems)")
        // What the snapshot copies under the lock still holds no reference.
        #expect(_isPOD(HotCounts.self))
    }

    @Test func `each bucket's UDP flows are counted by port, so that QUIC's share of port 443 can be read`() {
        var state = FilterState(tableBits: 8, batchCapacity: 64)
        let flows: [(Transport, PortClass)] = [(.udp, .https), (.udp, .https), (.tcp, .https), (.udp, .dns)]
        for (index, flow) in flows.enumerated() {
            let key = FlowKey(high: UInt64(index), low: 1)
            state.recordNewFlow(Samples.flow(key: key, transport: flow.0, port: flow.1), began: 0)
        }
        var identification = IdentificationState(batchCapacity: 64, cacheCapacity: 8)
        identification.learnForTest(TokenFacts(pid: 100, pidVersion: 1), PathClass(bucket: .chrome))
        swap(&state.batch, &identification.spare)
        identification.identifySpare()
        let chrome = identification.buckets[PathBucket.chrome.index]
        #expect(chrome.ports.https == 3)
        #expect(chrome.udpPorts.https == 2)
        #expect(chrome.udpPorts.dns == 1)
        #expect(chrome.outboundUDP == 3)
    }
}
