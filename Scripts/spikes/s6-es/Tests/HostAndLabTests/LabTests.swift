// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

/// The lab tool's list, its line of JSON, and its own files, made in a temporary folder. Nothing here makes a child.
enum LabTests {
    static func run(_ checker: inout Checker, in folder: String) {
        plan(&checker)
        line(&checker)
        file(&checker, in: folder + "/file")
        decoys(&checker, in: folder + "/decoys")
        refusedFolders(&checker, in: folder + "/refused")
        document(&checker)
    }

    /// The lab tool is not compiled with Shared/, so the sizes and the path the two must agree on are held together
    /// here.
    private static func plan(_ checker: inout Checker) {
        checker.equal(UInt64(LabPlan.burstChildren), LabTree.burst.expected, "the burst's children")
        checker.equal(UInt64(LabPlan.chainDepth), LabTree.chain.expected, "the chain's depth")
        let names = Set(LabScenario.allCases.map(\.rawValue))
        checker.expect(names.isSuperset(of: LabTree.allCases.map(\.rawValue)), "every tree is a scenario of its name")
        // The client keeps the largest family only, so each scenario must have more children than the one before it.
        checker.expect(
            LabPlan.forkedPrograms < LabPlan.spawnedPrograms && LabPlan.spawnedPrograms < LabPlan.burstChildren,
            "the three counts of children grow"
        )
        checker.equal(
            WatchList.paths.filter { $0.target == .decoys }.map(\.text),
            [Array((DecoyFolder.standard.path + "/").utf8)],
            "the decoy folder is the watch list's"
        )
        for decoy in DecoyFolder.standard.files {
            let bytes = decoy.path.utf8.map { CChar(bitPattern: $0) }
            checker.equal(WatchList.target(of: bytes.span, home: nil), .decoys, "a decoy's path on the watch list")
        }
        checker.equal(FirstProcess.number, 1, "the first process, as the lab tool takes it")
    }

    private static func line(_ checker: inout Checker) {
        var report = LabReport(
            scenario: .burst, startMs: 1, endMs: 2, elapsedNs: 3, outcome: .counted(planned: 40, done: 39, error: 35)
        )
        checker.expect(!report.outcome.complete, "fewer done than planned is not complete")
        checker.equal(
            report.line,
            #"{"scenario":"burst","startMs":1,"endMs":2,"elapsedNs":3,"planned":40,"done":39,"error":35}"#,
            "the line of a burst"
        )
        checker.expect(LabOutcome.counted(planned: 1, done: 1, error: 0).complete, "all done is complete")
        checker.expect(!LabOutcome.counted(planned: 1, done: 1, error: 5).complete, "an error is not complete")
        // Every scenario and every measure, read back: numbers beside fixed names, and no other text.
        report.outcome = LabOutcome(measures: Dictionary(uniqueKeysWithValues: LabMeasure.allCases.map { ($0, 7) }))
        for scenario in LabScenario.allCases {
            let line = LabReport(scenario: scenario, startMs: 1, endMs: 2, elapsedNs: 3, outcome: report.outcome).line
            let read = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any] ?? [:]
            checker.equal(read.count, 4 + LabMeasure.allCases.count, "the fields of a full line")
            checker.equal(read["scenario"] as? String, scenario.rawValue, "the scenario's name")
            checker.expect(read.filter { $0.key != "scenario" }.values.allSatisfy { $0 is NSNumber }, "numbers only")
            checker.expect(!line.contains("\n"), "one line")
        }
    }

    private static func file(_ checker: inout Checker, in folder: String) {
        mkdir(folder, 0o755)
        let file = FixedFile(path: folder + "/one.txt", text: "Fixed.\n")
        checker.equal(file.read(), FixedRead(error: ENOENT), "a file that is not there")
        checker.equal(file.make(), 0, "made")
        checker.equal(file.make(), 0, "made again, and left as it is")
        checker.equal(file.read(), FixedRead(opened: true, matched: true), "read back")
        checker.equal(file.openOnly(forWriting: true), 0, "opened for writing")
        checker.equal(file.read(), FixedRead(opened: true, matched: true), "opening for writing changed nothing")
        checker.equal(file.remove(), 0, "removed")
        checker.equal(file.remove(), 0, "removed again")
        checker.equal(access(file.path, F_OK), -1, "gone")

        // Somebody else's file at the path: longer, shorter or other text. It is neither written over nor removed.
        for text in ["Fixed.\nMore.", "Fixed.", "Other.\n", ""] {
            write(text, to: file.path)
            checker.equal(file.read(), FixedRead(opened: true), "another text does not match")
            checker.equal(file.make(), EEXIST, "another file is not written over")
            checker.equal(file.remove(), EFTYPE, "another file is not removed")
            checker.equal(contents(of: file.path), text, "another file is as it was")
            unlink(file.path)
        }

        // A link at the path, or a folder that is a link on the way to it.
        write("Fixed.\n", to: folder + "/aim.txt")
        symlink(folder + "/aim.txt", file.path)
        checker.equal(file.read(), FixedRead(error: ELOOP), "a link is not followed")
        checker.equal(file.make(), EEXIST, "a link is not written through")
        checker.equal(file.remove(), ELOOP, "a link is not removed")
        symlink(folder, folder + "-link")
        let through = FixedFile(path: folder + "-link/aim.txt", text: "Fixed.\n")
        checker.equal(through.read(), FixedRead(error: ELOOP), "a link on the way is not followed")
        checker.equal(FixedFile(path: folder, text: "x").remove(), EISDIR, "a folder is not removed")
    }

    private static func decoys(_ checker: inout Checker, in path: String) {
        let folder = DecoyFolder(path: path)
        checker.equal(folder.openFirst(opens: 5), .counted(planned: 5, done: 0, error: ENOENT), "no decoy to open")
        checker.equal(folder.remove(), .counted(planned: 3, done: 3, error: 0), "nothing to remove")
        checker.equal(folder.make(), .counted(planned: 3, done: 3, error: 0), "made")
        checker.equal(folder.make(), .counted(planned: 3, done: 3, error: 0), "made again")
        checker.equal(contents(of: path + "/decoy-1.txt"), DecoyFolder.text, "a decoy's text")
        var opened = LabOutcome.counted(planned: 12, done: 12, error: 0)
        opened.measures[.reads] = 6
        opened.measures[.writes] = 6
        checker.equal(folder.openEach(times: 2), opened, "three files, twice each, both ways")
        checker.equal(folder.openFirst(opens: 5), .counted(planned: 5, done: 5, error: 0), "opened five times")
        checker.equal(contents(of: path + "/decoy-1.txt"), DecoyFolder.text, "a decoy's text after its opens")

        // One decoy that cannot be opened for writing: counted, and the rest go on.
        chmod(path + "/decoy-2.txt", 0o444)
        var partly = LabOutcome.counted(planned: 6, done: 5, error: EACCES)
        partly.measures[.reads] = 3
        partly.measures[.writes] = 2
        checker.equal(folder.openEach(times: 1), partly, "one decoy refuses writing")

        // Somebody else's file in the folder: the decoys go, it and the folder stay.
        write("Other.\n", to: path + "/other.txt")
        checker.equal(
            folder.remove(),
            LabOutcome(measures: [.planned: 3, .done: 3, .error: Int64(ENOTEMPTY)], complete: false),
            "a folder with another file in it is not removed"
        )
        checker.equal(contents(of: path + "/other.txt"), "Other.\n", "another file is as it was")
        unlink(path + "/other.txt")
        checker.equal(folder.remove(), .counted(planned: 3, done: 3, error: 0), "removed")
        checker.equal(access(path, F_OK), -1, "the folder is gone")
    }

    /// What stands at the decoy folder's path and is not this account's own folder is refused, and nothing is made.
    private static func refusedFolders(_ checker: inout Checker, in path: String) {
        let refused = LabOutcome.counted(planned: 3, done: 0, error: EEXIST)
        let folder = DecoyFolder(path: path)
        write("", to: path)
        checker.equal(folder.make(), refused, "a file in the folder's place")
        unlink(path)
        mkdir(path + "-aim", 0o755)
        symlink(path + "-aim", path)
        checker.equal(folder.make(), refused, "a link in the folder's place")
        unlink(path)
        for mode in [mode_t(0o775), 0o757] {
            mkdir(path, 0o755)
            chmod(path, mode)
            checker.equal(folder.make(), refused, "a folder others may write in")
            rmdir(path)
        }
        // Every account may write in `/Users/Shared`, so another account could have made the folder there first.
        checker.equal(DecoyFolder(path: "/usr").make(), refused, "a folder of another account's")
    }

    private static func document(_ checker: inout Checker) {
        let file = FixedDocument.file(home: "/Users/example")
        checker.equal(file.path, "/Users/example/Documents/S6-fixed-text.txt", "the file in Documents")
    }

    private static func write(_ text: String, to path: String) {
        FileManager.default.createFile(atPath: path, contents: Data(text.utf8))
    }

    private static func contents(of path: String) -> String? {
        FileManager.default.contents(atPath: path).map { String(bytes: $0, encoding: .utf8) ?? "" }
    }
}
