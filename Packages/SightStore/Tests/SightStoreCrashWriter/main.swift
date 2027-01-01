// SPDX-License-Identifier: Apache-2.0

// Test only: writes vitals history as fast as it can until it is killed. CrashTests in SightStoreTests runs it, kills
// it with SIGKILL at a random moment, and checks what the database kept.
//
//     SightStoreCrashWriter <database path> <metrics> <simulated seconds per pull>
//
// Before each pull it prints `intends <Unix seconds>`, the wall clock the pull runs at: it can record nothing past
// then. After each pull returns it prints `committed <Unix seconds>`: the database has recorded everything before
// then. Each line is written straight to the pipe, before the step it describes, so where a kill lands needs no
// assumption.
// Simulated time carries on from what the database has recorded, so a run after a kill continues the same history.
//
//     SightStoreCrashWriter <database path> jobs <first day> <last day>
//
// Runs the jobs of the connection history instead, day after day, each day given by its first Unix second. It prints
// `intends <day>` before a day's calls and `committed <day>` after them.

import Foundation
import SightNet
import SightStore

/// Kills this process, and never goes on. On a dispatch queue, where the database writes, `raise` returns: the signal
/// goes to the process, and this thread runs on until another has taken it. On a busy Mac that is time to commit.
func killItself() -> Never {
    raise(SIGKILL)
    while true {
        pause()
    }
}

let arguments = CommandLine.arguments
if arguments.count == 4, arguments[2] == "erase" {
    let database = try await SightDatabase.open(at: URL(filePath: arguments[1]))
    let flows = FlowStore(database: database, classifier: DestinationClassifier(.listingNothing(suffixes: .notRead)))
    let before = arguments[3] == "before"
    try await flows.eraseEverything(with: MetricsStore(database: database)) {
        if before {
            killItself()
        }
    }
    killItself()
}

if arguments.count == 5, arguments[2] == "jobs", let first = Int64(arguments[3]), let last = Int64(arguments[4]) {
    do {
        try await DailyJobs(URL(filePath: arguments[1])).run(from: first, through: last)
    } catch {
        FileHandle.standardError.write(Data("failed: \(error)\n".utf8))
    }
    exit(1)
}

guard arguments.count == 4, let metricCount = Int(arguments[2]), let step = Double(arguments[3]) else {
    FileHandle.standardError.write(Data("""
    usage: SightStoreCrashWriter <database> <metrics> <seconds per pull>
           SightStoreCrashWriter <database> jobs <first day> <last day>\n
    """.utf8))
    exit(2)
}

do {
    let clock = WriterClock()
    let store = try await MetricsStore.open(at: URL(filePath: arguments[1]), clock: clock)
    let recorded = try await store.recordedThrough()
    clock.set(wall: recorded ?? WriterClock.start)
    let provider = FormulaProvider(clock: clock, metricCount: metricCount)
    while true {
        clock.advance(by: step)
        let intends = Int64(clock.now().wall.timeIntervalSince1970)
        FileHandle.standardOutput.write(Data("intends \(intends)\n".utf8))
        try await store.pull(from: provider)
        if let through = try await store.recordedThrough() {
            FileHandle.standardOutput.write(Data("committed \(Int64(through.timeIntervalSince1970))\n".utf8))
        }
    }
} catch {
    FileHandle.standardError.write(Data("failed: \(error)\n".utf8))
    exit(1)
}
