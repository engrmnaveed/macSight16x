// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

/// What each scenario does. The children are made in `Lab/Children.c`, the files in `Lab/FixedFiles.swift`.
enum LabWork {
    // One line for each scenario, so that a new one cannot be left out.
    // swiftlint:disable:next cyclomatic_complexity
    static func run(_ scenario: LabScenario) -> LabOutcome {
        switch scenario {
        case .home: home()
        case .forkThenExec: programs(LabPlan.forkedPrograms, S6LabWayForkThenExec)
        case .posixSpawn: programs(LabPlan.spawnedPrograms, S6LabWaySpawn)
        case .burst: burst()
        case .chain: chain()
        case .doubleFork: doubleFork()
        case .openHelper: openHelper()
        case .helper: helper()
        case .makeDecoys: DecoyFolder.standard.make()
        case .openDecoys: DecoyFolder.standard.openEach(times: LabPlan.opensPerDecoy)
        case .timeDecoys: DecoyFolder.standard.openFirst(opens: LabPlan.timedOpens)
        case .removeDecoys: DecoyFolder.standard.remove()
        case .makeDocument: file { $0.make() }
        case .readDocument: readDocument()
        case .readDocumentDetached: readDocumentDetached()
        case .removeDocument: file { $0.remove() }
        }
    }

    // MARK: Children

    /// Says whether the lab tool was started in the account's home folder, which the client learns from that start.
    private static func home() -> LabOutcome {
        let inHome = FileManager.default.currentDirectoryPath == NSHomeDirectory()
        return LabOutcome(measures: [.inHomeFolder: inHome ? 1 : 0], complete: inHome)
    }

    private static func programs(_ count: Int, _ way: S6LabWay) -> LabOutcome {
        var done = 0
        var last: Int32 = 0
        for _ in 0 ..< count {
            var status: Int32 = 0
            let error = s6_lab_run(S6LabProgramTrue, way, nil, 0, &status)
            if error == 0, status == 0 {
                done += 1
            } else {
                last = error == 0 ? status : error
            }
        }
        return .counted(planned: count, done: done, error: last)
    }

    private static func burst() -> LabOutcome {
        var done: Int32 = 0
        let error = s6_lab_burst(Int32(LabPlan.burstChildren), Int32(LabPlan.burstMilliseconds), &done)
        return .counted(planned: LabPlan.burstChildren, done: Int(done), error: error)
    }

    private static func chain() -> LabOutcome {
        var reached: Int32 = 0
        let error = s6_lab_chain(Int32(LabPlan.chainDepth), Int32(LabPlan.chainMilliseconds), &reached)
        return .counted(planned: LabPlan.chainDepth, done: Int(reached), error: error)
    }

    private static func doubleFork() -> LabOutcome {
        var adopted: Int32 = 0
        let error = s6_lab_double_fork(Int32(LabPlan.doubleForkMilliseconds), &adopted)
        return .counted(planned: 1, done: Int(adopted), error: error)
    }

    /// Asks the system, through its `open`, to start one new copy of the lab tool's own bundle in the background, with
    /// the one argument `helper`. The lab tool sees only that `open` did what it was asked, not the copy itself.
    private static func openHelper() -> LabOutcome {
        let arguments = ["-n", "-g", Bundle.main.bundlePath, "--args", LabScenario.helper.rawValue].map { strdup($0) }
        defer { arguments.forEach { free($0) } }
        var status: Int32 = 0
        let error = s6_lab_run(
            S6LabProgramOpen, S6LabWaySpawn, arguments.map { UnsafePointer($0) }, arguments.count, &status
        )
        let done = error == 0 && status == 0
        return .counted(planned: 1, done: done ? 1 : 0, error: error == 0 ? status : error)
    }

    private static func helper() -> LabOutcome {
        pause(LabPlan.helperMilliseconds)
        return LabOutcome()
    }

    // MARK: The file in Documents

    private static func file(_ work: (FixedFile) -> Int32) -> LabOutcome {
        let error = work(FixedDocument.file(home: NSHomeDirectory()))
        return .counted(planned: 1, done: error == 0 ? 1 : 0, error: error)
    }

    /// Reads the file once. A refusal is what the scenario measures, so it is not a failure.
    private static func readDocument() -> LabOutcome {
        let found = FixedDocument.file(home: NSHomeDirectory()).read()
        return LabOutcome(measures: [
            .opened: found.opened ? 1 : 0, .matched: found.matched ? 1 : 0, .error: Int64(found.error),
            .detached: isDetached ? 1 : 0,
        ])
    }

    /// Waits until the process that started the lab tool is gone, then reads the file.
    private static func readDocumentDetached() -> LabOutcome {
        let step = 50
        var waited = 0
        while !isDetached, waited < LabPlan.detachMilliseconds {
            pause(step)
            waited += step
        }
        var outcome = readDocument()
        outcome.complete = isDetached
        return outcome
    }

    /// Whether the first process is the lab tool's parent. **Verify**: that its number is 1 is the usual rule
    /// (`FirstProcess` in `Shared/Lab.swift`).
    private static var isDetached: Bool {
        getppid() == 1
    }

    private static func pause(_ milliseconds: Int) {
        usleep(useconds_t(milliseconds) * 1000)
    }
}
