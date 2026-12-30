// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import Security
import SightCore
import SightSampling
@testable import SightSamplingLive
import Testing

/// What the reader makes of a check that gave no answer (`AppleAnchorCheck.withoutTeam`). The system's answers come
/// from the test, and so do the signatures but in the last one.
struct UnansweredCheckTests {
    /// What the reader says of a signature where the check fails with a status.
    private static func read(
        _ status: OSStatus,
        team: String? = nil,
        mayBeMacOS: Bool = false
    ) -> Result<AppleAnchorCheck.Signature, AppleAnchorCheck.Failure> {
        AppleAnchorCheck.signature(
            asking: { _ in AppleAnchorCheck.validity(status: status) },
            // Whoever signs a file can write into it that it is part of macOS.
            reading: { .success(PlatformFlagTests.signature(flag: true, team: team, $0)) },
            mayBeMacOS: { mayBeMacOS }
        )
    }

    /// Statuses that programs with a bad certificate part were given on macOS 27.2; two of a certificate that is not
    /// good any more; two that say something of an app's folder, which only the reader of apps leaves alone; and one
    /// that nobody has named. The system has very many, so the rule has to hold for one that is on no list. The last
    /// are system error numbers that say something else than that the file cannot be read or is gone, the first of them
    /// as for an app whose `Info.plist` is a link.
    static let unanswered = BadCertificateTests.kinds.map(\.status) + [
        OSStatus(CSSMERR_APPLETP_INVALID_EMPTY_SUBJECT), OSStatus(CSSMERR_APPLETP_INVALID_AUTHORITY_ID),
        OSStatus(CSSMERR_APPLETP_UNKNOWN_CERT_EXTEN), errSecCoreFoundationUnknown, errSecDecode,
        OSStatus(CSSMERR_TP_CERT_REVOKED), OSStatus(CSSMERR_TP_CERT_EXPIRED),
        errSecCSUnsealedAppRoot, errSecCSWeakResourceRules, -1_234_567,
    ] + [ELOOP, EINVAL, ENOEXEC, EISDIR, EFBIG, ENAMETOOLONG, EFTYPE, EBADEXEC, EBADMACHO, 9999]
        .map { AppleAnchorCheck.posixBase + $0 }

    /// The signature is there to be read, and says that the program is no team's. That is all that is known: nothing
    /// says that it is not valid.
    @Test(arguments: Set(unanswered))
    func `a program that names no team was not checked, and is no part of macOS`(status: OSStatus) {
        #expect(Self.read(status) == .success(PlatformFlagTests.signature(flag: false, .notChecked)))
    }

    @Test(arguments: Set(unanswered))
    func `one that names a team, or may be part of macOS, stays not read`(status: OSStatus) {
        #expect(Self.read(status, team: "EXAMPLETM1") == .failure(.notChecked(status)))
        #expect(Self.read(status, mayBeMacOS: true) == .failure(.notChecked(status)))
    }

    /// The first is a browser that was updated and not opened again. Then the file that cannot be read or is gone, a
    /// fault of the system's, one that is gone, and four faults in how Sight asked. The numbers are the system's, of a
    /// file, its volume, or a moment with no means to read it.
    @Test(arguments: [
        errSecCSStaticCodeChanged, errSecCSSignatureNotVerifiable, errSecCSStaticCodeNotFound, errSecIO,
        errSecCSInternalError, errSecCSNoSuchCode,
        errSecCSInvalidFlags, errSecCSInvalidObjectRef, errSecCSObjectRequired, errSecCSUnimplemented,
    ] + [
        EPERM, EACCES, ESRCH, ENOENT, ENOTDIR, EIO, ENXIO, ENODEV, ESTALE, ETIMEDOUT, EDEVERR, EBADF,
        EINTR, ENOMEM, EAGAIN, EDEADLK, EMFILE, ENFILE,
    ].map { AppleAnchorCheck.posixBase + $0 })
    func `what says nothing of the signature stays not read`(status: OSStatus) {
        #expect(Self.read(status) == .failure(AppleAnchorCheck.failure(status)))
    }

    /// Were it taken for an answer about the program, every program that names no team would read as nobody's.
    @Test func `a requirement that Sight could not make says nothing of any program`() {
        guard case let .failure(failure) = AppleAnchorCheck.Requirement.made(nil, errSecAllocate) else {
            Issue.record("There is none")
            return
        }
        #expect(failure == .noRequirement(errSecAllocate))
        let read = AppleAnchorCheck.signature(
            asking: { _ in .failure(failure) }, reading: { .success(PlatformFlagTests.signature(flag: false, $0)) },
            mayBeMacOS: { false }
        )
        #expect(read == .failure(failure))
        #expect(LiveSignatureCalls.facts(read) == .failure(.notSupported))
    }

    /// Whether a program is part of macOS is the kernel's word. One of the two is macOS's, and the other is a copy that
    /// `codesign` signed.
    @Test(
        .tags(.live), .timeLimit(.minutes(10)),
        .enabled(if: FileManager.default.isExecutableFile(atPath: AdHocCopy.signer), "needs codesign to sign a copy")
    )
    func `of a program that runs the kernel says whether it is macOS's`() async throws {
        guard let copy = AdHocCopy(of: "/bin/sleep", identifier: "com.example.sleep") else {
            try Test.cancel("A copy could not be signed ad hoc here")
        }
        defer { copy.remove() }
        for (path, isMacOSs) in [("/bin/sleep", true), (copy.path, false)] {
            let child = try ChildProcess(path, [ChildProcess.outlastingTheTest])
            defer { child.stop() }
            try await child.waitUntilRead("the child runs its program") { $0.name == .known(ObservedString("sleep")) }
            let read = AppleAnchorCheck.check(pid: child.pid) { _, _, _ in errSecDecode }.map(\.validity)
            #expect(read == (isMacOSs ? .failure(.notChecked(errSecDecode)) : .success(.notChecked)))
        }
    }
}
