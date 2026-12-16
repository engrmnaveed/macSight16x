// SPDX-License-Identifier: Apache-2.0

@testable import S6Shared
import Testing

/// Calls `body` with the bytes as the client would hand them in: a span of C characters it cannot keep.
func withObserved<Result>(_ bytes: [UInt8], _ body: (Span<CChar>) -> Result) -> Result {
    let characters = bytes.map { CChar(bitPattern: $0) }
    return body(characters.span)
}

/// The same, for text.
func withObserved<Result>(_ text: String, _ body: (Span<CChar>) -> Result) -> Result {
    withObserved(Array(text.utf8), body)
}

/// Fixed values for the tests. None is a real identifier: the prefix is the reserved `.example` domain's, and the team
/// is made up. No test reads anything of the Mac it runs on.
enum Samples {
    static let hostBundleID = Array("example.sight".utf8)
    static let labSigningID = Array("example.sight.s6lab".utf8)
    static let team = Array("EXAMPLE123".utf8)

    static func own() throws -> OwnIdentity {
        try #require(OwnIdentity(hostBundleID: hostBundleID, labSigningID: labSigningID, team: team))
    }

    static func home() throws -> HomeFolder {
        try #require(withObserved("/Users/tester") { HomeFolder.validated($0) })
    }

    /// Byte strings no classifier should be troubled by: empty, a lone zero, control and high bytes, format
    /// directives, a path that climbs out, constants with something after them, and inputs at and past the length
    /// that is read.
    static let hostile: [[UInt8]] = [
        [],
        [0],
        [0, 0, 0, 0],
        Array(0x80 ... 0xFF),
        Array(0x01 ... 0x1F),
        Array("%s%n%x%@".utf8),
        Array("/Users/Shared/S6-decoys/../../../etc/x".utf8),
        Array("/Users/Shared/S6-decoys//x".utf8),
        Array("/Users/Shared/S6-decoys/\u{0}x".utf8),
        Array("com.apple.Terminal\u{0}".utf8),
        Array("com.apple.Terminal\n".utf8),
        Array("kTCCServiceCamera\u{0}".utf8),
        Array("Camera ".utf8),
        Array("Сamera".utf8), // The first letter is Cyrillic.
        Array(repeating: UInt8(ascii: "A"), count: ObservedBytes.longest),
        Array(repeating: UInt8(ascii: "A"), count: ObservedBytes.longest + 1),
        Array(repeating: UInt8(ascii: "/"), count: 100_000),
        Array(repeating: 0xFF, count: 70000),
    ]

    /// A report with every optional set and every array filled, so that the schema walk sees inside everything.
    static var report: S6Report {
        var report = S6Report()
        report.osVersion = OSVersionRecord(major: 27, minor: 2, patch: 1)
        report.buildStamp = 20_261_216_120_000
        report.written = ClockRecord(wallMs: 1_800_000_000_000, continuousNs: 9_000_000_000)
        report.clientStarted = ClockRecord(wallMs: 1_799_999_000_000, continuousNs: 8_000_000_000)
        report.clients = ClientRole.ordered.map { client in
            ClientRecord(
                client: client,
                startOutcomes: NewClientOutcome.ordered.map { OutcomeCount(outcome: $0, count: 1) },
                setupRefusals: SetupStep.ordered.map { SetupRefusalCount(step: $0, count: 1) },
                newStarts: 1,
                lost: 2,
                notAscending: 3,
                withoutSequence: 4,
                firstMessage: ClockRecord(wallMs: 5, continuousNs: 6)
            )
        }
        report.kinds = EventKind.ordered.map { kind in
            KindRecord(kind: kind, client: kind.client, events: 7, lost: 1, handling: histogram)
        }
        report.messageVersions = Array(repeating: 1, count: SpikeState.versionSlots)
        report.lineage = lineage
        report.lab = LabRecord(counts: LabCounts(labStarts: 1, largestFamily: 40), trees: LabCounts().trees)
        report.permissionChanges = permissionChanges
        report.permissionChangeCapacity = 512
        report.permissionChangesNotKept = 1
        report.startupItems = startupItems
        report.startupItemCapacity = 128
        report.startupItemsNotKept = 1
        report.fileOpens = fileOpens
        report.minutes = [minute(0), minute(1)]
        report.minuteCapacity = 1440
        report.minutesOverwritten = 1
        report.minuteClockBackwards = 1
        report.cost = ClientCostRecord(userCPUNs: 1, systemCPUNs: 2, residentBytes: 3, peakResidentBytes: 4)
        report.run = run
        return report
    }

    /// The client's run record with every field set.
    static var run: RunRecord {
        RunRecord(
            homeFolder: .known,
            homeCandidatesRefused: 1,
            homeTargetsAdded: 2,
            notNotify: 3,
            notOnList: 4,
            otherClientsKind: 5,
            spansWithoutBytes: 6,
            reportLockHeld: histogram,
            reportWrites: ReportWriteOutcome.ordered.map { WriteOutcomeCount(outcome: $0, count: 1) }
        )
    }

    static var histogram: HistogramRecord {
        var histogram = Log2Histogram()
        for value in [UInt64(0), 900, 5000, 1 << 40] {
            histogram.record(value)
        }
        return histogram.record
    }

    static var lineage: LineageRecord {
        var record = LineageRecord(tableCapacity: 16384, forks: 3, programStarts: 2, ends: 1)
        record.presence = [EventKind.processStart, .fork, .processEnd].map { PresenceRecord(kind: $0, seen: 1) }
        return record
    }

    /// One record per case of every enumeration a permission change holds.
    static var permissionChanges: [PermissionChangeRecord] {
        var records = PermissionKind.ordered.map { PermissionChangeRecord(kind: $0) }
        records += ServiceForm.ordered.map { PermissionChangeRecord(serviceForm: $0) }
        records += SubjectBucket.ordered.map { PermissionChangeRecord(subject: $0) }
        records += IdentityType.ordered.map { PermissionChangeRecord(identityType: $0) }
        records += PermissionChangeType.ordered.map { PermissionChangeRecord(change: $0) }
        records += AuthorizationRight.ordered.map { PermissionChangeRecord(right: $0) }
        records += AuthorizationReason.ordered.map { PermissionChangeRecord(reason: $0) }
        records += ProcessBucket.ordered.map { PermissionChangeRecord(instigator: $0, responsible: $0) }
        return records
    }

    static var startupItems: [StartupItemRecord] {
        var records = StartupItemType.ordered.map { StartupItemRecord(itemType: $0) }
        records += OwnerBucket.ordered.map { StartupItemRecord(added: false, owner: $0) }
        return records
    }

    static var fileOpens: [FileOpenCell] {
        var cells = WatchTarget.ordered.map { FileOpenCell(target: $0, opens: 1) }
        cells += FileAccess.ordered.map { FileOpenCell(access: $0, opens: 1) }
        return cells
    }

    static func minute(_ number: UInt64) -> MinuteRecord {
        MinuteRecord(
            minute: number,
            events: KindCounts(processStart: 1, fileOpen: 2),
            lost: KindCounts(fork: 1),
            lostByClient: ClientCounts(processes: 1, files: 2),
            newStarts: ClientCounts(processes: 1),
            handling: histogram,
            cost: ClientCostRecord(userCPUNs: 1),
            costSampled: true
        )
    }
}
