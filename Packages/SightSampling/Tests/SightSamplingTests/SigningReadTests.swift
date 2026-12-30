// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightSampling
import Synchronization
import Testing

/// Signatures read from a script: each call can change the process reader's script first, as a program replaced
/// while its signature is read would.
final class ScriptedSignatureCalls: SignatureCalls {
    let result: Result<SignatureFacts, ReadFailure>
    let during: @Sendable () -> Void

    init(_ result: Result<SignatureFacts, ReadFailure>, during: @escaping @Sendable () -> Void = {}) {
        self.result = result
        self.during = during
    }

    func signature(of _: Int32) -> Result<SignatureFacts, ReadFailure> {
        during()
        return result
    }
}

/// The rule that makes one signature reading, with the path it was read for.
struct SigningReadTests {
    static let tool = Fixture.key(40, started: 3)

    static let facts = SignatureFacts(
        identifier: "com.example.tool",
        teamIdentifier: "EXAMPLETM1",
        isPlatformBinary: false,
        isAdHoc: false,
        validity: .anchoredToApple
    )

    static func reading(
        _ script: ScriptedProcessCalls.Script = Kernel.script(tool),
        signature: Result<SignatureFacts, ReadFailure> = .success(facts),
        during: @escaping @Sendable (ScriptedProcessCalls) -> Void = { _ in }
    ) -> Result<SignatureReading, ReadFailure> {
        let calls = ScriptedProcessCalls(script)
        let read = SigningRead(
            process: ProcessRead(calls: calls, personUserID: Fixture.person),
            signatures: ScriptedSignatureCalls(signature) { during(calls) }
        )
        return read.reading(of: tool)
    }

    @Test func `a signature is read with the very path the process reader reports for the program`() throws {
        let reading = try Self.reading().get()
        let calls = ScriptedProcessCalls(Kernel.script(Self.tool))
        let facts = try ProcessRead(calls: calls, personUserID: Fixture.person).facts(of: Self.tool.pid).get()
        #expect(facts.executablePath == .known(reading.path))
        #expect(reading.identity == SigningIdentity(
            signingIdentifier: ObservedString("com.example.tool"),
            teamIdentifier: ObservedString("EXAMPLETM1"),
            isPlatformBinary: false,
            isAdHoc: false,
            validity: .anchoredToApple
        ))
    }

    @Test func `a program replaced while its signature is read gives no signature`() {
        let result = Self.reading { calls in
            calls.change { $0.paths[Self.tool.pid] = Kernel.bytes("/opt/example/bin/example-other") }
        }
        #expect(result == .failure(.gone))
    }

    @Test func `a pid that went to another process while the signature was read gives no signature`() {
        let result = Self.reading { calls in
            calls.change { $0.records[Self.tool.pid] = [Kernel.record(Fixture.key(Self.tool.pid, started: 9))] }
        }
        #expect(result == .failure(.gone))
    }

    @Test func `a process gone, or of another key, before the signature is read gives no signature`() {
        var script = Kernel.script(Self.tool)
        script.records[Self.tool.pid] = [Kernel.record(Self.tool, exited: true)]
        #expect(Self.reading(script) == .failure(.gone))
        script.records[Self.tool.pid] = [Kernel.record(Fixture.key(Self.tool.pid, started: 9))]
        #expect(Self.reading(script) == .failure(.gone))
    }

    @Test func `a path that cannot be read, or is not UTF-8, gives no signature: it would match no path`() {
        var script = Kernel.script(Self.tool)
        script.paths[Self.tool.pid] = .failure(.refused)
        #expect(Self.reading(script) == .failure(.refused))
        script.paths[Self.tool.pid] = .success([0x2F, 0xFF])
        #expect(Self.reading(script) == .failure(.notSupported))
    }

    @Test func `a signature that could not be read says why, and that nobody signed is an answer`() throws {
        for failure in ReadFailure.allCases {
            #expect(Self.reading(signature: .failure(failure)) == .failure(failure))
        }
        let unsigned = SignatureFacts(
            identifier: nil, teamIdentifier: nil, isPlatformBinary: false, isAdHoc: false, validity: .invalid
        )
        #expect(try Self.reading(signature: .success(unsigned)).get().identity == .ofNobody)
    }
}
