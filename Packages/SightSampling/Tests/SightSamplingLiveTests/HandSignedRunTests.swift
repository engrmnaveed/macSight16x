// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightSampling
@testable import SightSamplingLive
import Testing

/// When the programs of `HandSignedRunTests` may be started, and those of `SignedByNobodyTests`.
enum HandSignedRuns {
    /// Whether they were asked for (`SIGHT_START_HAND_SIGNED=1`).
    static var areAskedFor: Bool {
        ProcessInfo.processInfo.environment["SIGHT_START_HAND_SIGNED"] == "1"
    }

    /// Whether this is a run on GitHub's machine.
    static var areOnGitHub: Bool {
        ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true"
    }
}

/// That macOS runs programs with a bad certificate part, and what the reader then says of them.
///
/// **Off unless it is asked for.** It starts programs whose signatures were made by hand, and one such trial was
/// followed by a quarter of an hour in which no program started on a Mac. GitHub's machine is asked for it in each run
/// (`.github/workflows/ci.yml`). Do not ask for it on a Mac that anybody works on.
@Suite(
    .tags(.live), .timeLimit(.minutes(10)),
    .enabled(if: HandSignedRuns.areAskedFor, "starts programs signed by hand: SIGHT_START_HAND_SIGNED=1"),
    .enabled(if: FileManager.default.isExecutableFile(atPath: MadeCertificates.tool), "needs openssl")
)
struct HandSignedRunTests {
    /// Whatever the directory says of being part of macOS, as anybody can write.
    @Test(arguments: BadCertificateTests.kinds, [false, true])
    func `such a program runs, and is read as nobody's: not checked, and with no team`(
        _ kind: BadCertificateTests.Kind,
        saysMacOS: Bool
    ) async throws {
        let certificates = try MadeCertificates()
        defer { certificates.remove() }
        let (file, words) = (certificates.folder.appending(path: "cat"), certificates.folder.appending(path: "words"))
        try HandSigned(identifier: "com.example.hidden", saysMacOS: saysMacOS) { try kind.part(certificates, $0) }
            .write(to: file)
        try Data("it runs\n".utf8).write(to: words)
        // It writes what is in the file, and then waits for its standard input, which the test holds.
        let child = try ChildProcess(file.path, [words.path, "-"], keepingOutput: true)
        defer { child.stop() }
        do {
            try await child.waitForLine("it runs", "the program says itself that it runs")
        } catch {
            // Its output is closed. Where a signal ended it, macOS did so before the program could say a word.
            guard LiveWait.whyGiveUp == nil, child.exitStatus() == nil else { throw error }
            try Test.cancel("This macOS does not run such a program, so nobody hides in one")
        }

        if #available(macOS 27, *) {
            let said = AppleAnchorCheck.check(pid: child.pid, mayBeMacOS: { _ in true })
            #expect(said == .failure(.notChecked(kind.status)), "what macOS says of it, were it left as not read")
        }
        let facts = try #require(LiveSigningReaderTests.facts(child.pid))
        let reading = try LiveSigningReaderTests.reader.readSigning(of: facts.key).get()
        expectQuietly(reading.identity == BadCertificateTests.nobodys, "it is read as nobody's")
        expectQuietly(facts.executablePath == .known(reading.path), "its path is the process reader's")
    }
}

/// A suite that is left out is green. So a run on GitHub's machine that was not asked for the one above fails here.
struct HandSignedRunsAskedForTests {
    @Test func `a run on GitHub's machine starts the programs that were signed by hand`() {
        #expect(HandSignedRuns.areAskedFor || !HandSignedRuns.areOnGitHub, "ci.yml sets SIGHT_START_HAND_SIGNED")
    }
}
