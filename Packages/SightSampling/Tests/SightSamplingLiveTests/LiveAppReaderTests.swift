// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import Security
import SightActorsCore
import SightCore
import SightSampling
@testable import SightSamplingLive
import Testing

/// An app that a test makes in a temporary folder of its own, around a copy of a program that every Mac has. The test
/// removes it when done.
struct MadeBundle {
    let folder: URL

    /// Where the app is, in the spelling the test uses.
    var url: URL {
        folder.appending(path: "Example App.app")
    }

    var program: URL {
        url.appending(path: "Contents/MacOS/Example App")
    }

    /// Makes the app, signed ad hoc with an identifier, or with whatever signature the copied program has when that is
    /// `nil`.
    init(signedAs identifier: String? = "com.example.app") throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "sight-made-app-" + UUID().uuidString)
        for part in ["MacOS", "Resources"] {
            try FileManager.default.createDirectory(
                at: url.appending(path: "Contents/" + part), withIntermediateDirectories: true
            )
        }
        try FileManager.default.copyItem(at: URL(filePath: "/bin/sleep"), to: program)
        let properties = [
            "CFBundleIdentifier": "com.example.app", "CFBundleExecutable": "Example App",
            "CFBundlePackageType": "APPL", "CFBundleName": "Made Up",
        ]
        try PropertyListSerialization.data(fromPropertyList: properties, format: .xml, options: 0)
            .write(to: url.appending(path: "Contents/Info.plist"))
        try write("Contents/Resources/sealed.txt", "as it was")
        if let identifier, !AdHocCopy.sign(url.path, identifier: identifier) {
            remove()
            try Test.cancel("An app could not be signed ad hoc here")
        }
    }

    func write(_ path: String, _ text: String) throws {
        try Data(text.utf8).write(to: url.appending(path: path))
    }

    func remove() {
        try? FileManager.default.removeItem(at: folder)
    }
}

/// The reader of one app on the disk. It reads apps the test made and no other: which apps this Mac has is not looked
/// at, and a failure names what was checked and never what was read.
@Suite(
    .tags(.live), .timeLimit(.minutes(10)),
    .enabled(if: FileManager.default.isExecutableFile(atPath: AdHocCopy.signer), "needs codesign to sign an app")
)
struct LiveAppReaderTests {
    private static let reader = LiveAppReader()

    @Test func `an app is read with its name, its own program and its signature`() throws {
        let made = try MadeBundle()
        defer { made.remove() }
        let app = try #require(Self.reader.app(at: made.url))
        #expect(app.name == ObservedString("Made Up"))
        #expect(app.program.untrusted == app.place.untrusted + "/Contents/MacOS/Example App")
        let signing = try #require(app.signing)
        #expect(signing.signingIdentifier == ObservedString("com.example.app"))
        #expect(signing.validity == .validWithoutAppleAnchor)
        #expect(signing.isAdHoc && !signing.isPlatformBinary && signing.teamIdentifier == nil)
        #expect(Self.reader.isThere(app.place))
        made.remove()
        #expect(!Self.reader.isThere(app.place))
        #expect(Self.reader.app(at: made.url) == nil)
    }

    /// A list of browsers compares the two byte for byte. Were they spelled in two ways, no helper would be found in
    /// its app. The temporary folder has a spelling of its own that no process has.
    @Test func `an app's place and program are spelled as a running program's path is`() async throws {
        let made = try MadeBundle()
        defer { made.remove() }
        let link = made.folder.appending(path: "Link.app")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: made.url)
        let app = try #require(Self.reader.app(at: made.url))
        #expect(Self.reader.app(at: link) == app)
        #expect(Self.reader.app(at: made.url.appending(path: "/")) == app)

        let child = try ChildProcess(link.path + "/Contents/MacOS/Example App", [ChildProcess.outlastingTheTest])
        defer { child.stop() }
        try await child.waitUntilRead("the child runs the app's program") { $0.executablePath == .known(app.program) }
    }

    /// The name comes from there. That a file which was changed or added is found cannot be shown here: the system asks
    /// who signed an app before it reads those, and an app signed by a test never gets that far (architecture §16.9).
    @Test func `an app that says something else of itself than what was signed is not valid`() throws {
        let made = try MadeBundle()
        defer { made.remove() }
        let path = made.url.appending(path: "Contents/Info.plist")
        let text = try String(contentsOf: path, encoding: .utf8).replacing("Made Up", with: "Another")
        try made.write("Contents/Info.plist", text)
        #expect(Self.reader.app(at: made.url)?.signing?.validity == .invalid)
    }

    /// Anyone can put somebody else's signed program into an app of their own.
    @Test func `an app around a program that Apple signed is not Apple's`() throws {
        let made = try MadeBundle(signedAs: nil)
        defer { made.remove() }
        let app = try #require(Self.reader.app(at: made.url))
        #expect(app.signing?.validity != .anchoredToApple)
        #expect(app.signing?.isPartOfMacOS != true)
    }

    @Test func `a folder that is not called an app is none, whatever is in it`() throws {
        let made = try MadeBundle()
        defer { made.remove() }
        #expect(Self.reader.app(at: made.folder) == nil)
        let plain = made.folder.appending(path: "Example App")
        try FileManager.default.moveItem(at: made.url, to: plain)
        #expect(Self.reader.app(at: plain) == nil)
    }

    /// Without the first flag, validation may check revocation and notarization online (hard rule 6). Without the
    /// second, a program could lie in a copy of somebody's app beside what is sealed, and the copy would pass.
    @Test func `an app is checked against the fixed requirement, strictly, and with no network`() throws {
        let made = try MadeBundle()
        defer { made.remove() }
        var asked: [String?] = []
        let answer = { (status: OSStatus) in
            AppleAnchorCheck.app(at: made.url) { _, flags, requirement in
                var text: CFString?
                _ = SecRequirementCopyString(requirement, [], &text)
                asked.append(text as String?)
                #expect(flags == [.noNetworkAccess, SecCSFlags(rawValue: kSecCSStrictValidate)])
                return status
            }
        }
        #expect(answer(errSecSuccess)?.signature?.validity == .anchoredToApple)
        #expect(asked == ["anchor apple generic"], "it says nothing of being part of macOS, so that is not asked")
        for refusal in [errSecCSUnsealedAppRoot, errSecCSWeakResourceRules, errSecCSInternalError] {
            let unanswered = try #require(answer(refusal))
            #expect(unanswered.signature == nil && unanswered.program != nil, "it has a place all the same")
        }
    }

    /// One that carries the flag of macOS's own programs, which leave files out of their seal.
    @Test func `an app that says it is part of macOS is asked about twice, and not strictly`() throws {
        let made = try MadeBundle(signedAs: nil)
        defer { made.remove() }
        var asked: [String?] = []
        let app = AppleAnchorCheck.app(at: made.url) { _, flags, requirement in
            var text: CFString?
            _ = SecRequirementCopyString(requirement, [], &text)
            asked.append(text as String?)
            #expect(flags == [.noNetworkAccess])
            return errSecSuccess
        }
        #expect(asked == ["anchor apple generic", "anchor apple"])
        #expect(app?.signature?.isPlatformBinary == true)
    }
}
