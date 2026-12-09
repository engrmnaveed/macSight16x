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

import Foundation
import SightStore

let arguments = CommandLine.arguments
guard arguments.count == 4, let metricCount = Int(arguments[2]), let step = Double(arguments[3]) else {
    FileHandle.standardError.write(Data("usage: SightStoreCrashWriter <database> <metrics> <seconds per pull>\n".utf8))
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
