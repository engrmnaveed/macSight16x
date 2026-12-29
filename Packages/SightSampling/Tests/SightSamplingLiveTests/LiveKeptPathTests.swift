// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore
import SightSampling
@testable import SightSamplingLive
import Testing

/// What this Mac says of a program whose file is gone, and what the pass makes of it. Each test runs an ad hoc signed
/// copy of `/bin/cat` in a folder of its own, removes it, and reads no process but the one it started. It removes the
/// file only once the program has answered: one whose file goes while it is being launched ends there.
@Suite(
    .tags(.live),
    .timeLimit(.minutes(10)),
    .enabled(if: FileManager.default.isExecutableFile(atPath: AdHocCopy.signer), "needs codesign to sign a copy")
)
struct LiveKeptPathTests {
    /// The pass, given one process at each look.
    struct Pass {
        var state = SamplingState(configuration: SamplingConfiguration(
            personUserID: LiveProcessReader.currentUserID,
            connectionIDBase: UUID()
        ))
        var looks = 0.0

        /// The path the stream reports after a look that read these facts.
        mutating func path(after facts: ProcessFacts) -> Observed<ObservedString>? {
            looks += 1
            let reading = ProcessReading(pid: facts.key.pid, facts: .success(facts))
            _ = state.look(at: Date(timeIntervalSince1970: looks), causes: [], found: LookFindings(
                processes: .success(ProcessList(processes: [reading], isComplete: true)), signing: [:], sockets: [:]
            ))
            return state.runningProcesses.first?.executablePath
        }
    }

    @Test func `a program that runs on once its file is removed has no path to read, and keeps the one before`(
    ) async throws {
        guard let copy = AdHocCopy(of: "/bin/cat", identifier: "com.example.cat") else {
            try Test.cancel("A copy could not be signed ad hoc here")
        }
        let child = try ChildProcess(copy.path, [], keepingOutput: true)
        defer {
            child.stop()
            copy.remove()
        }
        child.send("runs")
        try await child.waitForLine("runs", "the copy has begun to run")
        let before = try #require(LiveProcessReaderTests.facts(child.pid))
        expectQuietly(before.executablePath.isKnown, "the path is read while the file is there")
        copy.remove()
        let after = try #require(LiveProcessReaderTests.facts(child.pid))
        expectQuietly(after.executablePath == .unknown(.notReported), "the system gives no path once the file is gone")
        expectQuietly(after.programIdentifier.isKnown, "the program's identifier is still read")
        expectQuietly(after.programIdentifier == before.programIdentifier, "and is the same")
        var pass = Pass()
        expectQuietly(pass.path(after: before) == before.executablePath, "the first look reports the path")
        expectQuietly(pass.path(after: after) == before.executablePath, "the look after the removal keeps it")
    }

    @Test func `a process that runs another program of the same short name, its file gone, keeps no path`(
    ) async throws {
        guard let copy = AdHocCopy(of: "/bin/cat", named: "zsh", identifier: "com.example.zsh") else {
            try Test.cancel("A copy could not be signed ad hoc here")
        }
        let script = "read line; exec \"$1\""
        let child = try ChildProcess("/bin/zsh", ["-c", script, "zsh", copy.path], keepingOutput: true)
        defer {
            child.stop()
            copy.remove()
        }
        let shell = LiveProcessReaderTests.path("/bin/zsh")
        try await child.waitUntilRead("the child runs the shell") { $0.executablePath == shell }
        let before = try #require(LiveProcessReaderTests.facts(child.pid))
        child.send("go")
        child.send("runs")
        try await child.waitForLine("runs", "the copy has begun to run in the shell's place")
        copy.remove()
        let after = try #require(LiveProcessReaderTests.facts(child.pid))
        expectQuietly(after.key == before.key && after.name == before.name, "the key and the short name are the same")
        expectQuietly(after.executablePath == .unknown(.notReported), "the system gives no path once the file is gone")
        expectQuietly(after.programIdentifier.isKnown, "the new program's identifier is read")
        var pass = Pass()
        expectQuietly(pass.path(after: before) == shell, "the first look reports the shell")
        expectQuietly(pass.path(after: after) == .unknown(.notReported), "the shell's path is not kept for the copy")
    }
}
