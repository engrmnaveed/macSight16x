// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import Security
import SightActorsCore
import SightCore
import SightSampling
@testable import SightSamplingLive
import Testing

/// The live signing reader on this Mac: pid 1, the test process and processes the test starts, nothing else. A failure
/// names what was checked, never a signature, a path or an identifier.
@Suite(.tags(.live))
struct LiveSigningReaderTests {
    static let reader = LiveSigningReader()
    static let processes = LiveProcessReader(personUserID: LiveProcessReader.currentUserID)

    static func facts(_ pid: Int32) -> ProcessFacts? {
        try? processes.readProcess(pid).facts.get()
    }

    @Test func `launchd's program: valid, anchored to Apple, part of macOS, read for the path the reader reports`() {
        guard let launchd = Self.facts(1), case let .success(reading) = Self.reader.readSigning(of: launchd.key) else {
            Issue.record("pid 1, or its signature, could not be read")
            return
        }
        expectQuietly(reading.identity.validity == .anchoredToApple, "it is anchored to Apple")
        expectQuietly(reading.identity.isPlatformBinary, "it is part of macOS")
        expectQuietly(!reading.identity.isAdHoc, "it is not signed ad hoc")
        // Q8: the signature's path is the very text the process reader reports, so the pass uses it.
        expectQuietly(launchd.executablePath == .known(reading.path), "its path is the process reader's")
    }

    @Test func `a child running a program of macOS: anchored, part of macOS, read for the path the reader reports`(
    ) async throws {
        let child = try ChildProcess("/bin/sleep", ["30"])
        defer { child.stop() }
        let sleep = Observed<ObservedString>.known(ObservedString("/bin/sleep"))
        let running = await eventually { Self.facts(child.pid)?.executablePath == sleep }
        expectQuietly(running, "the child runs its program")
        guard let facts = Self.facts(child.pid), case let .success(reading) = Self.reader.readSigning(of: facts.key)
        else {
            Issue.record("The child's signature could not be read")
            return
        }
        expectQuietly(reading.identity.validity == .anchoredToApple, "it is anchored to Apple")
        expectQuietly(reading.identity.isPlatformBinary, "it is part of macOS")
        expectQuietly(facts.executablePath == .known(reading.path), "its path is the process reader's")
        expectQuietly(reading.identity.signingIdentifier.untrusted.isEmpty == false, "it names an identifier")
    }

    @Test func `the test process's own signature is read, for its own path`() {
        guard let tested = Self.facts(getpid()),
              case let .success(reading) = Self.reader.readSigning(of: tested.key)
        else {
            Issue.record("The test process's signature could not be read")
            return
        }
        expectQuietly(reading.identity.validity != .notChecked, "it was checked against the requirement")
        expectQuietly(tested.executablePath == .known(reading.path), "its path is the process reader's")
    }

    @Test func `a key that is not the process on its pid gives no signature`() async throws {
        let tested = try #require(Self.facts(getpid()))
        let earlier = ProcessKey(pid: tested.key.pid, startMicroseconds: tested.key.startMicroseconds - 1)
        expectQuietly(Self.reader.readSigning(of: earlier) == .failure(.gone), "another key on the pid is gone")
        let child = try ChildProcess("/bin/sleep", ["30"])
        let key = await LiveProcessReaderTests.readable(child.pid)
        child.stop()
        if let key {
            expectQuietly(Self.reader.readSigning(of: key) == .failure(.gone), "a process reaped is gone")
        }
    }
}

/// What a status of the one validity check says. No process is read.
struct AppleAnchorCheckTests {
    @Test func `success is anchored, a failed requirement is valid but not anchored, a bad signature is invalid`() {
        #expect(AppleAnchorCheck.validity(status: errSecSuccess) == .success(.anchoredToApple))
        #expect(AppleAnchorCheck.validity(status: errSecCSReqFailed) == .success(.validWithoutAppleAnchor))
        for status in [errSecCSUnsigned, errSecCSSignatureFailed, errSecCSGuestInvalid] {
            #expect(AppleAnchorCheck.validity(status: status) == .success(.invalid))
        }
    }

    @Test func `a file on disk that no longer matches the running code was not checked, and is never invalid`() {
        // The running code was valid, and the file at its path, which the requirement is evaluated on, is another
        // (an app updated in place while it runs): the anchor could not be checked.
        let changed = errSecCSStaticCodeChanged
        #expect(AppleAnchorCheck.validity(status: changed) == .failure(.notChecked(changed)))
        #expect(!AppleAnchorCheck.invalidSignatureStatuses.contains(changed))
        #expect(LiveSignatureCalls.facts(.failure(.notChecked(changed))) == .failure(.notSupported))
    }

    @Test func `a missing process, a refusal and any other failure are told apart`() {
        #expect(AppleAnchorCheck.validity(status: errSecCSNoSuchCode) == .failure(.noSuchProcess))
        #expect(AppleAnchorCheck.validity(status: 100_000 + ESRCH) == .failure(.noSuchProcess))
        #expect(AppleAnchorCheck.validity(status: 100_000 + EPERM) == .failure(.notPermitted))
        #expect(AppleAnchorCheck
            .validity(status: errSecCSInternalError) == .failure(.notChecked(errSecCSInternalError)))
    }

    @Test func `the seam's words for each answer`() {
        #expect(LiveSignatureCalls.validity(.anchoredToApple) == .anchoredToApple)
        #expect(LiveSignatureCalls.validity(.validWithoutAppleAnchor) == .validWithoutAppleAnchor)
        #expect(LiveSignatureCalls.validity(.invalid) == .invalid)
        #expect(LiveSignatureCalls.facts(.failure(.noSuchProcess)) == .failure(.gone))
        #expect(LiveSignatureCalls.facts(.failure(.notPermitted)) == .failure(.refused))
        #expect(LiveSignatureCalls.facts(.failure(.notChecked(errSecCSInternalError))) == .failure(.notSupported))
    }
}
