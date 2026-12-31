// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import Security
import SightActorsCore
import SightCore
import SightSampling
@testable import SightSamplingLive
import Testing

/// `/bin/cat` for Intel processors, in a temporary folder, with its signature taken off by `codesign`. macOS starts a
/// program for the Mac's own processor only with a signature, and one for Intel processors without any.
struct UnsignedIntelProgram {
    /// Whether Rosetta is there to run it. Where it isn't, starting one would ask the person to install it.
    static var canRun: Bool {
        FileManager.default.fileExists(atPath: "/Library/Apple/usr/libexec/oah/libRosettaRuntime")
    }

    let folder: URL

    var url: URL {
        folder.appending(path: "cat")
    }

    /// `nil` where the Mac's own program has no Intel half any more, or its signature cannot be taken off.
    init?() throws {
        let whole = try Data(contentsOf: URL(filePath: "/bin/cat"))
        guard let half = Self.intelHalf(of: whole) else { return nil }
        folder = FileManager.default.temporaryDirectory.appending(path: "sight-unsigned-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        try half.write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        guard try ChildProcess(AdHocCopy.signer, ["--remove-signature", url.path]).exitStatus() == 0 else {
            remove()
            return nil
        }
    }

    func remove() {
        try? FileManager.default.removeItem(at: folder)
    }

    /// `<mach-o/fat.h>`: the number of halves, and 20 bytes for each: its processor, offset and size among them.
    private static func intelHalf(of program: Data) -> Data? {
        func number(_ offset: Int) -> Int {
            program[offset ..< offset + 4].reduce(0) { $0 << 8 | Int($1) }
        }
        guard program.count > 8, number(0) == 0xCAFE_BABE else { return nil }
        return (0 ..< number(4)).map { 8 + 20 * $0 }.first { number($0) == 0x0100_0007 }.map { half in
            Data(program[number(half + 8) ..< number(half + 8) + number(half + 12)])
        }
    }
}

/// A copy of `/bin/cat`, or of its half for Intel processors alone, that `codesign` signed ad hoc, and what its file
/// holds with that signature and without any.
struct SignedProgram {
    let url: URL
    let whole, unsigned: Data
    private let folder: URL

    /// `nil` where a copy cannot be made or signed here.
    init?(isForIntel: Bool) throws {
        if isForIntel {
            guard let half = try UnsignedIntelProgram() else { return nil }
            (folder, url) = (half.folder, half.url)
        } else {
            guard let copy = AdHocCopy(of: "/bin/cat", identifier: "com.example.cat") else { return nil }
            (folder, url) = (copy.folder, URL(filePath: copy.path))
            guard try ChildProcess(AdHocCopy.signer, ["--remove-signature", copy.path]).exitStatus() == 0 else {
                copy.remove()
                return nil
            }
        }
        unsigned = try Data(contentsOf: url)
        guard AdHocCopy.sign(url.path, identifier: "com.example.cat") else {
            try? FileManager.default.removeItem(at: folder)
            return nil
        }
        whole = try Data(contentsOf: url)
    }

    func remove() {
        try? FileManager.default.removeItem(at: folder)
    }
}

/// A file that names nobody: whether that says that nobody signed the program that runs, or only that the file is not
/// whole (docs/engineering/store.md §15.9). Nothing here is signed by hand. What stands in place of a running program's
/// file is read and never started.
///
/// **The two tests that start a program are off unless they are asked for,** as `HandSignedRunTests` is and by the same
/// word. GitHub's machine is asked for them in each run.
struct SignedByNobodyTests {
    private static func signature(_ identifier: String?, team: String? = nil) -> AppleAnchorCheck.Signature {
        AppleAnchorCheck.Signature(
            identifier: identifier, teamIdentifier: team, isPlatformBinary: false, isAdHoc: false, validity: .invalid
        )
    }

    private typealias Read = Result<AppleAnchorCheck.Signature, AppleAnchorCheck.Failure>

    /// In doubt less is kept: with the kernel's word for a signature, the program may be the person's browser.
    @Test func `a program is nobody's where its file names nobody and the kernel has no signature for it either`() {
        let nobodys = Self.signature(nil)
        #expect(AppleAnchorCheck.namingNobody(nobodys) { false } == .success(nobodys))
        #expect(AppleAnchorCheck.namingNobody(nobodys) { true } == Read.failure(.fileNamesNobody))
        // Nobody has seen one that names a team and no identifier. It may be that team's.
        let team = Self.signature(nil, team: "EXAMPLETM1")
        #expect(AppleAnchorCheck.namingNobody(team) { false } == Read.failure(.fileNamesNobody))
    }

    /// An empty text is an identifier that somebody wrote.
    @Test(arguments: ["com.example.tool", ""], [false, true])
    func `one that has an identifier is read as it is, and the kernel is not asked`(
        identifier: String, namesTeam: Bool
    ) {
        let read = Self.signature(identifier, team: namesTeam ? "EXAMPLETM1" : nil)
        var isAsked = false
        let answer = AppleAnchorCheck.namingNobody(read) {
            isAsked = true
            return true
        }
        #expect(answer == .success(read) && !isAsked)
    }

    /// Words of the kernel on running code. The valid bit is taken away once the code is changed while it runs, as when
    /// a browser's file is written over, and what is left still says that there was a signature.
    static let words: [(status: UInt32?, mayBeSigned: Bool)] = [
        (0, false),
        // It gives none.
        (nil, true),
        // What was seen on macOS 27.2 of a copy that `codesign` signed, for each kind of processor.
        (0x2200_0201, true), (0x2200_0001, true),
        // The valid bit alone, and the one that says no more than that there is a signature.
        (0x0000_0001, true), (0x2000_0000, true),
        // No longer valid: ad hoc and hard, and hard with nothing else.
        (0x2000_0102, true), (0x0000_0100, true),
        // Any other flag, which nobody here can name.
        (0x8000_0000, true),
    ]

    @Test(arguments: words)
    func `only a word of the kernel's that is 0 says that there is no signature`(
        status: UInt32?, mayBeSigned: Bool
    ) {
        #expect(AppleAnchorCheck.mayHoldSignature(status: status.map(SecCodeStatus.init)) == mayBeSigned)
    }

    /// The Mac's own processor runs nothing without a signature, so the kernel holds one for the test process. Were its
    /// word always no, a browser would be nobody's while its file is being written.
    @Test func `the kernel holds a signature for the test process`() throws {
        #expect(try AppleAnchorCheck.mayHoldSignature(AppleAnchorCheck.guest(pid: getpid()).get()))
    }

    /// The whole check of the test process, as if its file named nobody. By the kernel's own word it was signed.
    @Test func `the check of a process whose file names nobody asks the kernel`() {
        let nobodys = Self.signature(nil)
        #expect(AppleAnchorCheck.check(
            pid: getpid(), checkValidity: { _, _, _ in errSecCSUnsigned }, reading: { _, _ in .success(nobodys) }
        ) == .failure(.fileNamesNobody))
        #expect(AppleAnchorCheck.check(
            pid: getpid(), checkValidity: { _, _, _ in errSecCSUnsigned }, reading: { _, _ in .success(nobodys) },
            mayHoldSignature: { _ in false }
        ) == .success(nobodys))
    }

    @Test(
        .tags(.live), .timeLimit(.minutes(10)),
        .enabled(if: HandSignedRuns.areAskedFor, "starts an unsigned program: SIGHT_START_HAND_SIGNED=1"),
        .enabled(if: UnsignedIntelProgram.canRun, "needs Rosetta to run a program for Intel processors"),
        .enabled(if: FileManager.default.isExecutableFile(atPath: AdHocCopy.signer), "needs codesign")
    )
    func `a program for Intel processors that nobody signed runs, and is read as nobody's`() async throws {
        guard let program = try UnsignedIntelProgram() else {
            try Test.cancel("An unsigned program for Intel processors could not be made here")
        }
        defer { program.remove() }
        // It waits for its standard input, which the test holds.
        let child = try ChildProcess(program.url.path, [])
        defer { child.stop() }
        try await child.waitUntilRead("the child runs its program") { $0.name == .known(ObservedString("cat")) }
        let facts = try #require(LiveSigningReaderTests.facts(child.pid))
        let reading = try LiveSigningReaderTests.reader.readSigning(of: facts.key).get()
        expectQuietly(reading.identity == .ofNobody, "it is read, and names nobody")
        expectQuietly(facts.executablePath == .known(reading.path), "its path is the process reader's")
    }

    /// What is at a running program's path while a new version of it is written there.
    enum Unfinished: CaseIterable {
        case nothingYet, theBeginning, aHalf, zerosAtTheEnd
        /// One that nobody signed, as somebody could put there.
        case unsigned

        func content(of whole: Data, unsigned: Data) -> Data {
            switch self {
            case .nothingYet: Data()
            case .theBeginning: whole.prefix(1024)
            case .aHalf: whole.prefix(whole.count / 2)
            case .zerosAtTheEnd: whole.prefix(whole.count / 2) + Data(count: whole.count - whole.count / 2)
            case .unsigned: unsigned
            }
        }
    }

    /// Which program runs, and how its file is changed.
    enum Update: CaseIterable {
        /// A new file under the old name, as most updates write it.
        case newFile, newFileForIntel
        /// The file itself is written over. That can take the kernel's valid bit away, or end the program.
        case inPlace, inPlaceForIntel

        var isForIntel: Bool {
            self == .newFileForIntel || self == .inPlaceForIntel
        }

        var isInPlace: Bool {
            self == .inPlace || self == .inPlaceForIntel
        }
    }

    /// What kind of answer the reader gave, for the text of a test that fails: one of these words, and never anything
    /// that was read of this Mac.
    private static func kind(of read: Result<SignatureReading, ReadFailure>) -> String {
        switch read {
        case let .failure(failure): failure.rawValue
        case let .success(reading) where reading.identity == .ofNobody: "an identity, nobody's"
        case let .success(reading) where reading.identity.isPartOfMacOS: "an identity, macOS's own"
        case let .success(reading) where reading.identity.teamIdentifier != nil: "an identity, a team's"
        case .success: "an identity that names no team"
        }
    }

    /// Taken for nobody's, the person's browser would be somebody else's while it is being updated, and where they
    /// browse would be stored until the browser is opened again.
    @Test(
        .tags(.live), .timeLimit(.minutes(10)),
        .enabled(if: HandSignedRuns.areAskedFor, "changes the file of what it starts: SIGHT_START_HAND_SIGNED=1"),
        .enabled(if: FileManager.default.isExecutableFile(atPath: AdHocCopy.signer), "needs codesign to sign a copy"),
        arguments: Unfinished.allCases, Update.allCases
    )
    func `a signed program that runs is not nobody's while its file is being written`(
        unfinished: Unfinished, update: Update
    ) async throws {
        guard !update.isForIntel || UnsignedIntelProgram.canRun else {
            try Test.cancel("Needs Rosetta to run a program for Intel processors")
        }
        guard let program = try SignedProgram(isForIntel: update.isForIntel) else {
            try Test.cancel("A copy could not be signed ad hoc here")
        }
        defer { program.remove() }
        let child = try ChildProcess(program.url.path, [], keepingOutput: true)
        defer { child.stop() }
        // The kernel names it before it has begun to run. One whose file goes while it is being launched ends there.
        child.send("runs")
        try await child.waitForLine("runs", "the copy has begun to run")
        let facts = try #require(LiveSigningReaderTests.facts(child.pid))
        let content = unfinished.content(of: program.whole, unsigned: program.unsigned)
        try content.write(to: program.url, options: update.isInPlace ? [] : .atomic)
        let read = LiveSigningReaderTests.reader.readSigning(of: facts.key)
        let answer = Self.kind(of: read)
        if update.isInPlace {
            expectQuietly(
                read == .failure(.notSupported) || read == .failure(.gone),
                "not read, or macOS ended it; the answer: \(answer)"
            )
            return
        }
        expectQuietly(read == .failure(.notSupported), "not read; the answer: \(answer)")
        if unfinished == .unsigned {
            let said = AppleAnchorCheck.check(pid: child.pid)
            expectQuietly(said == .failure(.fileNamesNobody), "only the kernel's word tells it from nobody's")
        }
    }
}
