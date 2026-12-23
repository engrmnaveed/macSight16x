// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

/// The host's reading and saving of the report, its lines, and its attempt at a database, on files made in a temporary
/// folder. The host's buttons, its window and its permission prompts are not compiled into the test program.
enum HostTests {
    static func run(_ checker: inout Checker, in folder: String) {
        events(&checker)
        requests(&checker)
        health(&checker)
        summary(&checker)
        reading(&checker, in: folder + "/reading")
        saving(&checker, in: folder + "/saving")
        databases(&checker, in: folder + "/databases")
        containers(&checker, in: folder + "/containers")
    }

    private static func events(_ checker: inout Checker) {
        let event = HostEvent(
            id: 1, timeMs: 5, kind: .promptReturned, words: [PermissionKind.camera, PermissionState.allowed],
            numbers: [1, -2]
        )
        checker.equal(event.text, "promptReturned camera allowed 1 -2", "an event's text")
        checker.equal(
            Set(HostEventKind.allCases.map(\.rawValue)).count, HostEventKind.allCases.count,
            "every event has its own name"
        )
    }

    /// What the system answers to each kind of request is recorded as that kind's own event.
    private static func requests(_ checker: inout Checker) {
        // Done, done after a restart, failed.
        let expected: KeyValuePairs<ExtensionRequestKind, [HostEventKind]> = [
            .activation: [.activationCompleted, .activationCompletesAfterRestart, .activationFailed],
            .deactivation: [.deactivationCompleted, .deactivationCompletesAfterRestart, .deactivationFailed],
            .properties: [.statusFinished, .statusFinished, .statusFailed],
        ]
        checker.equal(expected.map(\.key), ExtensionRequestKind.allCases, "every kind of request")
        for (kind, events) in expected {
            checker.equal(
                [kind.finished(afterRestart: false), kind.finished(afterRestart: true), kind.failed], events,
                "the events of the request for \(kind)"
            )
        }
        let none = ExtensionRequestKind.status(ofCopies: [])
        checker.equal(none.map(\.kind), [.statusNone], "no copy of the client is an event of its own")
        checker.equal(none.map(\.numbers), [[]], "with no number")
        let two = ExtensionRequestKind.status(ofCopies: [[1, 0, 0, 5], [0, 0, 1, 4]])
        checker.equal(two.map(\.kind), [.statusFound, .statusFound], "one event for each copy")
        checker.equal(two.map(\.numbers), [[1, 0, 0, 5], [0, 0, 1, 4]], "with its numbers")
    }

    // MARK: Reports made here

    /// A report of a client at work: written at `written`, each client started once.
    private static func report(writtenMs: Int64) -> S6Report {
        var state = SpikeState()
        for client in ClientRole.allCases {
            state.noteStartAttempt(client, outcome: .success, minute: 0)
        }
        return state.report(ReportContext(
            written: ClockRecord(wallMs: writtenMs), clientStarted: ClockRecord(wallMs: 60000)
        ))
    }

    private static func health(_ checker: inout Checker) {
        let working = report(writtenMs: 1_000_000)
        let now = ClientHealth(working, nowMs: 1_030_999)
        checker.expect(now.isReporting, "a recent report of two started clients")
        checker.equal(now.numbers, [30, 1, 0, 1, 0], "its numbers")
        checker.expect(ClientHealth(working, nowMs: 1_150_000).isReporting, "at the edge")
        checker.expect(!ClientHealth(working, nowMs: 1_151_000).isReporting, "past it")
        checker.expect(!ClientHealth(working, nowMs: 900_000).isReporting, "written in the future")
        checker.expect(!ClientHealth(S6Report(), nowMs: 0).isReporting, "a report that names no client")

        // Before Full Disk Access, the system refuses both clients.
        var state = SpikeState()
        for client in ClientRole.allCases {
            state.noteStartAttempt(client, outcome: .notPermitted, minute: 0)
            state.noteStartAttempt(client, outcome: .notPermitted, minute: 0)
        }
        let refused = ClientHealth(state.report(ReportContext()), nowMs: 0)
        checker.expect(!refused.isReporting, "two refused clients")
        checker.equal(refused.numbers, [0, 0, 2, 0, 2], "their numbers")
    }

    private static func summary(_ checker: inout Checker) {
        var full = report(writtenMs: 120_000)
        full.permissionChanges = (0 ..< 45).map {
            PermissionChangeRecord(
                minute: UInt64($0), kind: .camera, serviceForm: .documentedName, subject: .ours,
                identityType: .bundleID, change: .create, right: .allowed, reason: .userConsent,
                instigator: .apple, responsible: .ours
            )
        }
        full.startupItems = [StartupItemRecord(minute: 3, itemType: .app, instigator: .ours, app: .ours)]
        full.fileOpens = [FileOpenCell(target: .decoys, access: .read, opener: .ourLab, opens: 30)]
        let lines = ReportSummary.lines(of: full) { "t\($0 / 1000)" }
        checker.equal(lines.first, "written t120 clientStarted t60", "the first line")
        for line in [
            "client files lost 0 success 1", "tree burst seen 0 expected 40", "kind permissionChange events 0 lost 0",
            "open decoys read by ourLab 30", "startupItem t240 added app owner account by ours app ours",
        ] {
            checker.expect(lines.contains(line), "holds: \(line)")
        }
        let changes = lines.filter { $0.hasPrefix("permission ") }
        checker.equal(changes.count, ReportSummary.mostRecords, "the newest changes alone")
        checker.equal(
            changes.first,
            "permission t2700 camera create allowed userConsent subject ours bundleID by apple for ours"
                + " service documentedName",
            "the newest change first"
        )
        // Minutes and counts at their largest are shown, and stop nothing.
        full.permissionChanges = [PermissionChangeRecord(minute: .max)]
        full.lab.counts.labStarts = .max
        checker.expect(!ReportSummary.lines(of: full) { "\($0)" }.isEmpty, "the largest numbers")
    }

    // MARK: Files

    private static func failure(_ body: () throws(ReportFailure) -> some Any) -> HostEventKind? {
        do {
            _ = try body()
            return nil
        } catch {
            return error.kind
        }
    }

    private static func reading(_ checker: inout Checker, in folder: String) {
        mkdir(folder, 0o755)
        let file = URL(filePath: folder + "/report.json")
        checker.equal(failure { () throws(ReportFailure) in try ReportFiles.read(file) }, .reportMissing, "no report")
        let made = report(writtenMs: 120_000)
        let bytes = (try? ReportFile.bytes(of: made)) ?? []
        write(Data(bytes), to: file.path)
        checker.equal((try? ReportFiles.read(file))?.report, made, "the client's bytes read back")
        checker.equal((try? ReportFiles.read(file))?.data, Data(bytes), "the bytes as they were")
        write(Data(bytes.dropLast(10)), to: file.path)
        checker.equal(
            failure { () throws(ReportFailure) in try ReportFiles.read(file) }, .reportNotDecoded, "half a report"
        )
        truncate(file.path, off_t(ReportFile.largestBytes) + 1)
        checker.equal(
            failure { () throws(ReportFailure) in try ReportFiles.read(file) }, .reportTooLarge, "a report too large"
        )
        checker.equal(
            failure { () throws(ReportFailure) in try ReportFiles.read(URL(filePath: folder)) }, .reportMissing,
            "a folder in the report's place"
        )
    }

    private static func saving(_ checker: inout Checker, in folder: String) {
        let made = report(writtenMs: 120_000)
        let data = Data((try? ReportFile.bytes(of: made)) ?? [])
        let events = [HostEvent(id: 0, timeMs: 5, kind: .startupItemState, words: [], numbers: [1])]
        let place = URL(filePath: folder + "/deep")
        let save = { (found: ClientReport?, stamp: Int64) in
            failure { () throws(ReportFailure) in try ReportFiles.save(found, events: events, stamp: stamp, in: place) }
        }
        checker.equal(save(ClientReport(data: data, report: made), 7), nil, "saved, its folder made")
        checker.equal(FileManager.default.contents(atPath: place.path + "/s6-report-7.json"), data, "the report's copy")
        let own = FileManager.default.contents(atPath: place.path + "/s6-host-7.json") ?? Data()
        checker.equal(
            String(bytes: own, encoding: .utf8),
            #"[{"event":"startupItemState","numbers":[1],"timeMs":5,"words":[]}]"#,
            "the host's own events"
        )
        checker.equal(save(ClientReport(data: Data(), report: made), 7), .reportNotSaved, "never written over")
        checker.equal(FileManager.default.contents(atPath: place.path + "/s6-report-7.json"), data, "still the first")
        checker.equal(save(nil, 8), nil, "the events alone")
        checker.equal(access(place.path + "/s6-report-8.json", F_OK), -1, "no report where none was read")
        checker.equal(
            ReportFiles.stamp(Date(timeIntervalSince1970: 1_798_848_123)), 20_270_102_000_203, "a stamp in UTC"
        )
    }

    private static func databases(_ checker: inout Checker, in folder: String) {
        mkdir(folder, 0o755)
        let path = folder + "/made.db"
        checker.equal(PermissionDatabases.attempt(path), DatabaseAttempt(error: ENOENT), "no file")
        for (length, read) in [(0, 0), (5, 5), (16, 16), (4096, 16)] {
            write(Data(repeating: 0x53, count: length), to: path)
            checker.equal(
                PermissionDatabases.attempt(path), DatabaseAttempt(opened: true, headerBytes: read), "\(length) bytes"
            )
        }
        chmod(path, 0)
        checker.equal(PermissionDatabases.attempt(path), DatabaseAttempt(error: EACCES), "a file it may not open")
        checker.equal(DatabaseAttempt(error: EPERM).numbers, [0, 0, 1], "a refusal's numbers")
        symlink(path, path + "-link")
        checker.equal(PermissionDatabases.attempt(path + "-link"), DatabaseAttempt(error: ELOOP), "a link")
    }

    /// The account's database in the system's containers: only an entry whose name is a UUID, and that holds the
    /// database, is found.
    private static func containers(_ checker: inout Checker, in folder: String) {
        checker.equal(PermissionDatabases.search(in: folder), ContainerSearch(error: ENOENT), "no folder")
        let found = "00000000-0000-4000-8000-00000000000A"
        let inside = "/Data/" + PermissionDatabases.place
        for name in [found, "not-a-container"] {
            let place = URL(filePath: folder + "/" + name + inside)
            try? FileManager.default.createDirectory(
                at: place.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            write(Data("made up".utf8), to: place.path)
        }
        mkdir(folder + "/00000000-0000-4000-8000-00000000000B", 0o755)
        checker.equal(
            PermissionDatabases.search(in: folder), ContainerSearch(paths: [folder + "/" + found + inside]),
            "the one container with a database"
        )
        chmod(folder, 0)
        checker.equal(
            PermissionDatabases.search(in: folder), ContainerSearch(error: EACCES), "a folder it may not list"
        )
        chmod(folder, 0o755)
    }

    private static func write(_ data: Data, to path: String) {
        FileManager.default.createFile(atPath: path, contents: data)
    }
}
