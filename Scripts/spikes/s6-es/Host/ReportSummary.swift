// SPDX-License-Identifier: Apache-2.0

/// Whether the client is at work, as its newest report tells it.
struct ClientHealth: Sendable, Equatable {
    /// The client writes its report about once a minute; one older than this says it has stopped.
    static let recentSeconds: Int64 = 150

    /// Seconds since the report was written; below zero when the clock was set back since.
    var ageSeconds: Int64
    /// For each client, in the order of `ClientRole`: how often it was started, and how often it was refused as not
    /// permitted (no Full Disk Access).
    var started: [UInt64]
    var notPermitted: [UInt64]

    init(_ report: S6Report, nowMs: Int64) {
        ageSeconds = (nowMs - report.written.wallMs) / 1000
        started = ClientRole.allCases.map { Self.count(.success, of: $0, in: report) }
        notPermitted = ClientRole.allCases.map { Self.count(.notPermitted, of: $0, in: report) }
    }

    /// The report is recent, and each of the two clients was started at least once.
    var isReporting: Bool {
        (0 ... Self.recentSeconds).contains(ageSeconds) && started.allSatisfy { $0 > 0 }
    }

    var numbers: [Int64] {
        [ageSeconds] + zip(started, notPermitted).flatMap { [Int64(clamping: $0), Int64(clamping: $1)] }
    }

    private static func count(_ outcome: NewClientOutcome, of role: ClientRole, in report: S6Report) -> UInt64 {
        report.clients.filter { $0.client == role }.flatMap(\.startOutcomes)
            .filter { $0.outcome == outcome }.reduce(0) { $0 &+ $1.count }
    }
}

/// The client's report as lines to read beside the runbook: fixed names and numbers, the newest records first. A list
/// is cut to its newest records here, never in the file the host saves.
enum ReportSummary {
    /// The most permission changes and startup items shown.
    static let mostRecords = 40

    /// `time` writes a moment, in milliseconds since 1970, as the window shows it.
    static func lines(of report: S6Report, time: (Int64) -> String) -> [String] {
        let start = report.clientStarted.wallMs
        func minute(_ minute: UInt64) -> String {
            time(start &+ Int64(clamping: minute) &* 60000)
        }
        return head(report, time: time) + report.clients.map(client) + report.kinds.map(kind)
            + report.lab.trees.map { "tree \($0.tree.rawValue) seen \($0.seen) expected \($0.expected)" }
            + lineage(report)
            + report.fileOpens.map {
                "open \($0.target.rawValue) \($0.access.rawValue) by \($0.opener.rawValue) \($0.opens)"
            }
            + report.permissionChanges.suffix(mostRecords).reversed().map { change($0, at: minute($0.minute)) }
            + report.startupItems.suffix(mostRecords).reversed().map { item($0, at: minute($0.minute)) }
    }

    private static func head(_ report: S6Report, time: (Int64) -> String) -> [String] {
        let version = report.osVersion
        return [
            "written \(time(report.written.wallMs)) clientStarted \(time(report.clientStarted.wallMs))",
            "macOS \(version.major).\(version.minor).\(version.patch) build \(report.buildStamp)",
            "homeFolder \(report.run.homeFolder.rawValue) refused \(report.run.homeCandidatesRefused)",
            "messages notNotify \(report.run.notNotify) notOnList \(report.run.notOnList)"
                + " otherClientsKind \(report.run.otherClientsKind)",
            "kept permissionChanges \(report.permissionChanges.count) notKept \(report.permissionChangesNotKept)"
                + " startupItems \(report.startupItems.count) notKept \(report.startupItemsNotKept)",
        ]
    }

    private static func client(_ record: ClientRecord) -> String {
        let outcomes = record.startOutcomes.filter { $0.count >= 1 }.map { "\($0.outcome.rawValue) \($0.count)" }
        let refusals = record.setupRefusals.filter { $0.count >= 1 }.map { "refused.\($0.step.rawValue) \($0.count)" }
        return (["client \(record.client.rawValue) lost \(record.lost)"] + outcomes + refusals)
            .joined(separator: " ")
    }

    private static func kind(_ record: KindRecord) -> String {
        "kind \(record.kind.rawValue) events \(record.events) lost \(record.lost)"
    }

    /// What the runbook reads after each of the lab tool's scenarios.
    private static func lineage(_ report: S6Report) -> [String] {
        let lab = report.lab.counts
        let all = report.lineage
        return [
            "lab starts \(lab.labStarts) forks \(lab.labForks) ends \(lab.labEnds)"
                + " endsMatchingFork \(lab.labEndsMatchingFork)",
            "lineage forks \(all.forks) programStarts \(all.programStarts) matched \(all.programStartsMatched)"
                + " untracked \(all.programStartsUntracked) ends \(all.ends) unmatched \(all.endsUnmatched)"
                + " tableFull \(all.tableFull)",
        ]
    }

    private static func change(_ record: PermissionChangeRecord, at time: String) -> String {
        "permission \(time) \(record.kind.rawValue) \(record.change.rawValue) \(record.right.rawValue)"
            + " \(record.reason.rawValue) subject \(record.subject.rawValue) \(record.identityType.rawValue)"
            + " by \(record.instigator.rawValue) for \(record.responsible.rawValue)"
            + " service \(record.serviceForm.rawValue)"
    }

    private static func item(_ record: StartupItemRecord, at time: String) -> String {
        "startupItem \(time) \(record.added ? "added" : "removed") \(record.itemType.rawValue)"
            + " owner \(record.owner.rawValue) by \(record.instigator.rawValue) app \(record.app.rawValue)"
            + (record.legacy ? " legacy" : "") + (record.managed ? " managed" : "")
    }
}
