// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import S6Shared
import Testing

/// The bytes of the report file: the same report always gives the same bytes, they read back as the report, and the
/// largest report the bounds allow fits the limit.
struct ReportEncodingTests {
    @Test func `the bytes read back as the report, end with a line break, and do not change between writes`() throws {
        let report = Samples.report
        let bytes = try ReportFile.bytes(of: report)
        #expect(bytes.last == 0x0A)
        #expect(try ReportFile.bytes(of: report) == bytes)
        #expect(try JSONDecoder().decode(S6Report.self, from: Data(bytes)) == report)
    }

    @Test func `the file and its temporary sibling have fixed names in the same folder`() {
        #expect(ReportFile.name == "s6-report.json")
        #expect(ReportFile.temporaryName.hasPrefix(ReportFile.name))
        #expect(!ReportFile.name.contains("/") && !ReportFile.temporaryName.contains("/"))
    }

    /// Every list at its bound and every count at its largest: the largest report the standard bounds can make.
    private static var largestReport: S6Report {
        var report = Samples.report
        let most = UInt64.max
        var histogram = HistogramRecord(count: most, sumNs: most, maxNs: most, p50Ns: most, p90Ns: most, p99Ns: most)
        histogram.p999Ns = most
        histogram.log2Counts = Array(repeating: most, count: Log2Histogram.bucketCount)
        let counts = KindCounts(
            processStart: most, fork: most, processEnd: most, permissionChange: most, startupItemAdded: most,
            startupItemRemoved: most, fileOpen: most
        )
        report.minutes = (0 ..< UInt64(MinuteRing.standardCapacity)).map { minute in
            MinuteRecord(
                minute: most - minute,
                events: counts,
                lost: counts,
                lostByClient: ClientCounts(processes: most, files: most),
                newStarts: ClientCounts(processes: most, files: most),
                handling: histogram,
                cost: ClientCostRecord(
                    userCPUNs: most,
                    systemCPUNs: most,
                    residentBytes: most,
                    peakResidentBytes: most
                ),
                costSampled: true
            )
        }
        report.kinds = report.kinds.map { record in
            var record = record
            record.handling = histogram
            return record
        }
        report.permissionChanges = Array(
            repeating: PermissionChangeRecord(minute: most, kind: .documentsFolder, serviceForm: .nameAfterLetters),
            count: Capacities.standard.permissionChanges
        )
        report.startupItems = Array(
            repeating: StartupItemRecord(minute: most, itemType: .loginItem, owner: .account),
            count: Capacities.standard.startupItems
        )
        report.fileOpens = WatchTarget.ordered.flatMap { target in
            FileAccess.ordered.flatMap { access in
                ProcessBucket.ordered.map { FileOpenCell(target: target, access: access, opener: $0, opens: most) }
            }
        }
        return report
    }

    @Test func `the largest report the bounds allow is under the limit`() throws {
        let bytes = try ReportFile.bytes(of: Self.largestReport)
        #expect(bytes.count < ReportFile.largestBytes / 2, "\(bytes.count) bytes")
    }
}
