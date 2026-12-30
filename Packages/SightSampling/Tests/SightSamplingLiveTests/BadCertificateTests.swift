// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import Security
import SightActorsCore
import SightCore
import SightSampling
@testable import SightSamplingLive
import Testing

/// Programs whose signature has a certificate part that is none, or none for code. Left as not read, each would pass
/// for a browser's in a browser's folder for as long as it runs (docs/engineering/store.md §15.9).
///
/// The programs are the test's own, and so are the certificates. A failure names what was checked, and never anything
/// that was read of this Mac.
@Suite(
    .tags(.live), .timeLimit(.minutes(10)),
    .enabled(if: FileManager.default.isExecutableFile(atPath: MadeCertificates.tool), "needs openssl")
)
struct BadCertificateTests {
    /// One kind of bad certificate part: the status that macOS 27.2 gives for it, and how it is made.
    struct Kind: CustomTestStringConvertible, Sendable {
        let testDescription: String
        let status: OSStatus
        let part: @Sendable (MadeCertificates, Data) throws -> Data

        init(_ name: String, _ status: OSStatus, _ part: @escaping @Sendable (MadeCertificates, Data) throws -> Data) {
            testDescription = name
            self.status = status
            self.part = part
        }
    }

    /// A part in which nobody signed anything (RFC 5652, `SignedData` with no signer), with the digests it names.
    private static func signedByNobody(digests: [UInt8]) -> Data {
        let content: [UInt8] = [0x02, 1, 1, 0x31, UInt8(digests.count)] + digests
            + [0x30, 11, 0x06, 9, 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 1, 7, 1, 0x31, 0]
        let count = UInt8(content.count)
        return Data([0x30, count + 15, 0x06, 9, 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 1, 7, 2]
            + [0xA0, count + 2, 0x30, count] + content)
    }

    /// A part signed by a certificate that says this of itself, and by itself.
    private static func signed(_ name: String, _ status: Int, saying extensions: String) -> Kind {
        Kind(name, OSStatus(status)) { certificates, directory in
            try certificates.make("own", extensions)
            return try certificates.sign(directory, by: "own")
        }
    }

    /// A part signed by a certificate for code whose issuer, which another issued, says this of itself.
    private static func issued(
        _ name: String,
        _ status: Int,
        byOneSaying extensions: String,
        issuedByOneSaying first: String = MadeCertificates.forIssuing
    ) -> Kind {
        Kind(name, OSStatus(status)) { certificates, directory in
            try certificates.make("first", first)
            try certificates.make("issuer", extensions, by: "first")
            try certificates.make("own", MadeCertificates.forCode, by: "issuer")
            return try certificates.sign(directory, by: "own", beside: ["issuer", "first"])
        }
    }

    static let kinds = [
        Kind("nothing in it", errSecUnknownFormat) { _, _ in Data() },
        Kind("a few bytes of nonsense", errSecUnknownFormat) { _, _ in Data([1, 2, 3, 4]) },
        Kind("signed by nobody", errSecAllocate) { _, _ in signedByNobody(digests: []) },
        Kind("signed by nobody, with a digest that nobody knows", errSecInternalComponent) { _, _ in
            signedByNobody(digests: [0x30, 3, 0x06, 1, 0x2A])
        },
        signed(
            "a certificate that may not sign", CSSMERR_APPLETP_INVALID_KEY_USAGE,
            saying: "basicConstraints=critical,CA:false\nkeyUsage=critical,keyEncipherment"
        ),
        signed(
            "a certificate for a web server", CSSMERR_APPLETP_INVALID_EXTENDED_KEY_USAGE,
            saying: "keyUsage=critical,digitalSignature\nextendedKeyUsage=serverAuth"
        ),
        signed(
            "a certificate that asks for something nobody knows", CSSMERR_APPLETP_UNKNOWN_CRITICAL_EXTEN,
            saying: MadeCertificates.forCode + "\n1.2.3.4.5=critical,ASN1:UTF8String:x"
        ),
        signed(
            "a certificate that asks for a policy it has not", CSSMERR_TP_INVALID_CERTIFICATE,
            saying: MadeCertificates.forCode + "\npolicyConstraints=critical,requireExplicitPolicy:0"
        ),
        Kind("a certificate without its issuer", OSStatus(CSSMERR_TP_NOT_TRUSTED)) {
            try $0.make("issuer", MadeCertificates.forIssuing)
            try $0.make("own", MadeCertificates.forCode, by: "issuer")
            return try $0.sign($1, by: "own")
        },
        issued(
            "an issuer that is none", CSSMERR_APPLETP_INVALID_CA,
            byOneSaying: "basicConstraints=critical,CA:false\nkeyUsage=critical,digitalSignature"
        ),
        issued(
            "an issuer that does not say it is one", CSSMERR_APPLETP_NO_BASIC_CONSTRAINTS,
            byOneSaying: "subjectKeyIdentifier=hash"
        ),
        issued(
            "an issuer that may have none below it", CSSMERR_APPLETP_PATH_LEN_CONSTRAINT,
            byOneSaying: MadeCertificates.forIssuing,
            issuedByOneSaying: "basicConstraints=critical,CA:true,pathlen:0\nkeyUsage=critical,keyCertSign"
        ),
    ]

    @Test func `every status that is read has a program that shows it`() {
        #expect(Set(Self.kinds.map(\.status)) == AppleAnchorCheck.badCertificateStatuses)
    }

    /// Whatever the directory says of being part of macOS, as anybody can write.
    @Test(arguments: kinds, [false, true])
    func `such a program runs, and is read as nobody's: not valid, and with no team`(
        _ kind: Kind,
        saysMacOS: Bool
    ) async throws {
        let certificates = try MadeCertificates()
        defer { certificates.remove() }
        let file = certificates.folder.appending(path: "sleep")
        try HandSigned(identifier: "com.example.hidden", saysMacOS: saysMacOS) { try kind.part(certificates, $0) }
            .write(to: file)
        let child = try ChildProcess(file.path, [ChildProcess.outlastingTheTest])
        defer { child.stop() }
        let runs = Observed<ObservedString>.known(ObservedString("sleep"))
        var facts: ProcessFacts?
        try await eventually("the child runs the program, or macOS ended it", standing: child.standing) {
            facts = LiveSigningReaderTests.facts(child.pid)
            return child.hasExited || facts?.name == runs
        }
        guard !child.hasExited, let facts else {
            try Test.cancel("This macOS does not run such a program, so nobody hides in one")
        }

        if #available(macOS 27, *) {
            let said = AppleAnchorCheck.check(pid: child.pid, mayBeMacOS: { _ in true })
            #expect(said == .failure(.notChecked(kind.status)), "what macOS says of it, were it left as not read")
        }
        let reading = try LiveSigningReaderTests.reader.readSigning(of: facts.key).get()
        expectQuietly(reading.identity == Self.nobodys, "it is read as nobody's")
        expectQuietly(facts.executablePath == .known(reading.path), "its path is the process reader's")
    }

    static let nobodys = SigningIdentity(
        signingIdentifier: ObservedString("com.example.hidden"),
        teamIdentifier: nil,
        isPlatformBinary: false,
        isAdHoc: false,
        validity: .invalid
    )

    /// An app and its running program are read alike. Were the app not read where its program is, a browser that the
    /// person built with such a signature would lose the cover of its place (docs/engineering/store.md §19.1).
    ///
    /// macOS ended each program that was tried with such a signature and a team in it. Of a file nobody can say so, and
    /// a browser's that is half written looks like that.
    @Test(arguments: kinds)
    func `an app with such a program is read as nobody's too, but not where it names a team or macOS`(
        _ kind: Kind
    ) throws {
        let certificates = try MadeCertificates()
        defer { certificates.remove() }
        let made = try MadeBundle(signedAs: nil)
        defer { made.remove() }
        func signing(team: String? = nil, saysMacOS: Bool = false) throws -> SigningIdentity? {
            try HandSigned(identifier: "com.example.hidden", team: team, saysMacOS: saysMacOS) {
                try kind.part(certificates, $0)
            }.write(to: made.program)
            return try #require(LiveAppReader().app(at: made.url)).signing
        }
        #expect(try signing() == Self.nobodys)
        #expect(try signing(team: "EXAMPLETM1") == nil)
        #expect(try signing(saysMacOS: true) == nil)
    }

    // MARK: - What stays not read

    /// Statuses that a check can fail with beside those, the file that no longer matches what runs first: that is the
    /// browser which was updated and not opened again.
    static let left = [
        errSecCSStaticCodeChanged, errSecCSInternalError, errSecCSSignatureNotVerifiable, errSecCSStaticCodeNotFound,
        errSecCSSignatureUntrusted, errSecCSReqInvalid, errSecNotAvailable, errSecIO, errSecDecode,
        OSStatus(CSSMERR_TP_CERT_REVOKED), OSStatus(CSSMERR_TP_CERT_EXPIRED), OSStatus(CSSMERR_TP_INVALID_ANCHOR_CERT),
        OSStatus(CSSMERR_TP_VERIFY_ACTION_FAILED),
    ]

    @Test func `every other failure stays not read, and so does each of macOS's own programs`() async throws {
        guard let copy = AdHocCopy(of: "/bin/sleep", identifier: "com.example.sleep") else {
            try Test.cancel("A copy could not be signed ad hoc here")
        }
        defer { copy.remove() }
        let somebodys = try ChildProcess(copy.path, [ChildProcess.outlastingTheTest])
        let macOSs = try ChildProcess("/bin/sleep", [ChildProcess.outlastingTheTest])
        defer {
            somebodys.stop()
            macOSs.stop()
        }
        for child in [somebodys, macOSs] {
            try await child.waitUntilRead("the child runs its program") { $0.name == .known(ObservedString("sleep")) }
        }
        // What the reader says where the system's answer comes from the test.
        let check = { (child: ChildProcess, status: OSStatus) in
            AppleAnchorCheck.check(pid: child.pid) { _, _, _ in status }.map(\.validity)
        }
        for status in Self.left {
            #expect(check(somebodys, status) == .failure(.notChecked(status)))
        }
        for status in AppleAnchorCheck.badCertificateStatuses {
            #expect(check(somebodys, status) == .success(.invalid))
            #expect(check(macOSs, status) == .failure(.notChecked(status)), "the kernel says that it is macOS's")
        }
    }

    /// No program that runs can show it: macOS ended each one, as is said above.
    @Test func `a signature that names a team stays not read`() {
        for status in AppleAnchorCheck.badCertificateStatuses {
            for (team, isRead) in [("EXAMPLETM1", false), (nil, true)] {
                let named = PlatformFlagTests.signature(flag: false, team: team, .invalid)
                let read = AppleAnchorCheck.withoutTeam(
                    .notChecked(status), mayBeMacOS: { false }, reading: { _ in .success(named) }
                )
                #expect(read == (isRead ? .success(named) : .failure(.notChecked(status))))
            }
        }
    }
}
