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
        #expect(Self.reader.defaultBrowser(named: made.url) == .app(app))
        #expect(Self.reader.currentApp(at: app.place) == app)
        made.remove()
        #expect(Self.reader.currentApp(at: app.place) == nil)
        #expect(Self.reader.app(at: made.url) == nil)
    }

    /// The person's default browser is on the list wherever macOS says it is. Were there no app in place of one that
    /// cannot be read, it would be taken for macOS having named none, and where the browser connects would be stored.
    @Test(arguments: ["its program may be run and not read", "nothing is in it"])
    func `an app that cannot be read has its place, and no signature`(state: String) throws {
        let made = try MadeBundle()
        defer { made.remove() }
        let place = try #require(LiveAppReader.kernelPath(of: made.url))
        if state == "nothing is in it" {
            try FileManager.default.removeItem(at: made.url.appending(path: "Contents"))
        } else {
            try FileManager.default.setAttributes([.posixPermissions: 0o111], ofItemAtPath: made.program.path)
        }
        let app = try #require(Self.reader.app(at: made.url))
        #expect(app.place == ObservedString(place))
        #expect(app.name == ObservedString("Example App"))
        #expect(app.signing == nil)
        #expect(Self.reader.defaultBrowser(named: made.url) == .app(app))
        #expect(Self.reader.currentApp(at: app.place) == app)
    }

    // MARK: - The default browser

    /// A folder that is not called an app, with a link beside it that is.
    private static func linked(_ made: MadeBundle) throws -> (folder: URL, link: URL) {
        let folder = made.folder.appending(path: "Example Web")
        try FileManager.default.moveItem(at: made.url, to: folder)
        let link = made.folder.appending(path: "Named.app")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: folder)
        return (folder, link)
    }

    /// What the reader says where the system's answer to the check comes from the test, whose apps no team has signed.
    private static func answer(_ url: URL, checked status: OSStatus) -> DefaultBrowser {
        reader.defaultBrowser(named: url) { AppleAnchorCheck.app(at: $0) { _, _, _ in status } }
    }

    @Test func `macOS names no default browser, or one that is not there`() throws {
        let made = try MadeBundle()
        defer { made.remove() }
        #expect(Self.reader.defaultBrowser(named: nil) == .notNamed)
        let gone = made.folder.appending(path: "Gone.app")
        #expect(Self.reader.defaultBrowser(named: gone) == .notOneApp)
        let link = made.folder.appending(path: "Named.app")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: gone)
        #expect(Self.reader.defaultBrowser(named: link) == .notOneApp, "a link that leads to nothing")
    }

    /// Nobody can say what is there, so it cannot be shown to be one app.
    @Test func `a link to where Sight cannot look is no default browser`() throws {
        let made = try MadeBundle()
        defer { made.remove() }
        let files = FileManager.default
        let closed = made.folder.appending(path: "Closed")
        try files.createDirectory(at: closed, withIntermediateDirectories: true)
        try files.moveItem(at: made.url, to: closed.appending(path: "Example App.app"))
        let link = made.folder.appending(path: "Named.app")
        try files.createSymbolicLink(at: link, withDestinationURL: closed.appending(path: "Example App.app"))
        try files.setAttributes([.posixPermissions: 0], ofItemAtPath: closed.path)
        defer { try? files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: closed.path) }
        #expect(Self.reader.defaultBrowser(named: link) == .notOneApp)
    }

    /// Its programs run under the path of the app, and nothing runs under the link's.
    @Test func `a default browser that is reached by a link is where the link leads`() throws {
        let made = try MadeBundle()
        defer { made.remove() }
        let link = made.folder.appending(path: "Named.app")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: made.url)
        let app = try #require(Self.reader.app(at: made.url))
        #expect(Self.reader.defaultBrowser(named: link) == .app(app))
    }

    /// The folder's place would stand for the app that lies in it, and for any other that comes to lie there. The
    /// link's would stand for nothing that runs, and nobody would be told that the browser is off the list.
    @Test func `a folder with another app in it is no default browser, nor is a link to one`() throws {
        let made = try MadeBundle()
        defer { made.remove() }
        #expect(Self.reader.defaultBrowser(named: made.folder) == .notOneApp)
        let link = FileManager.default.temporaryDirectory.appending(path: "sight-named-\(UUID().uuidString).app")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: made.folder)
        defer { try? FileManager.default.removeItem(at: link) }
        #expect(Self.reader.defaultBrowser(named: link) == .notOneApp)
    }

    @Test func `a folder that is not called an app is the browser where it passes the check, by a link too`() throws {
        let made = try MadeBundle()
        defer { made.remove() }
        let (folder, link) = try Self.linked(made)
        let place = try #require(LiveAppReader.kernelPath(of: folder))
        for url in [folder, link] {
            guard case let .app(app) = Self.answer(url, checked: errSecSuccess) else {
                Issue.record("It was not taken for an app")
                return
            }
            #expect(app.place == ObservedString(place), "never the link's own place")
            #expect(app.program == ObservedString(place + "/Contents/MacOS/Example App"))
            #expect(app.name == ObservedString("Made Up"))
            #expect(app.signing?.validity == .anchoredToApple)
        }
        // Such a place stays on the list, and who signs there is asked again each time: here nobody Sight can tell.
        let now = try #require(Self.reader.currentApp(at: ObservedString(place)))
        #expect(now.place == ObservedString(place) && now.signing?.isAdHoc == true)
    }

    @Test func `a folder that is not called an app is no browser where it does not pass, by a link neither`() throws {
        let made = try MadeBundle()
        defer { made.remove() }
        let (folder, link) = try Self.linked(made)
        for url in [folder, link] {
            // Something lies beside it; a file was changed; the check gave no answer; no team signed it, and then the
            // check says nothing of what lies beside it.
            for status in [errSecCSUnsealedAppRoot, errSecCSBadResource, errSecCSInternalError, errSecCSReqFailed] {
                #expect(Self.answer(url, checked: status) == .notOneApp)
            }
            #expect(Self.reader.defaultBrowser(named: url) == .notOneApp, "as the system itself answers")
        }
    }

    /// Such an app gets the plain check, which passes whatever lies beside it.
    @Test func `a folder that says it is part of macOS is no default browser`() throws {
        let made = try MadeBundle(signedAs: nil)
        defer { made.remove() }
        let folder = made.folder.appending(path: "Example Web")
        try FileManager.default.moveItem(at: made.url, to: folder)
        #expect(Self.answer(folder, checked: errSecSuccess) == .notOneApp)
    }

    // MARK: - Where an app is now

    /// What runs there runs under the path that the link leads to.
    @Test(arguments: ["the app", "a folder above it"])
    func `the place of an app is followed through a link that stands there now`(link: String) throws {
        let made = try MadeBundle()
        defer { made.remove() }
        let files = FileManager.default
        let (old, new) = (made.folder.appending(path: "Old"), made.folder.appending(path: "New"))
        try files.createDirectory(at: old, withIntermediateDirectories: true)
        let app = old.appending(path: "Example App.app")
        try files.moveItem(at: made.url, to: app)
        let kept = try #require(Self.reader.app(at: app)).place
        if link == "the app" {
            try files.createDirectory(at: new, withIntermediateDirectories: true)
            try files.moveItem(at: app, to: new.appending(path: "Example App.app"))
            try files.createSymbolicLink(at: app, withDestinationURL: new.appending(path: "Example App.app"))
        } else {
            try files.moveItem(at: old, to: new)
            try files.createSymbolicLink(at: old, withDestinationURL: new)
        }
        let now = try #require(Self.reader.currentApp(at: kept))
        #expect(now.place != kept)
        #expect(now == Self.reader.app(at: new.appending(path: "Example App.app")))
    }

    /// Its place on the list would stand for every app in it.
    @Test func `a link to a folder that is no app leads nowhere`() throws {
        let made = try MadeBundle()
        defer { made.remove() }
        let kept = try #require(Self.reader.app(at: made.url)).place
        let folder = made.folder.appending(path: "Apps")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: made.url, to: folder.appending(path: "Example App.app"))
        try FileManager.default.createSymbolicLink(at: made.url, withDestinationURL: folder)
        #expect(Self.reader.currentApp(at: kept) == nil)
        try FileManager.default.removeItem(at: folder)
        #expect(Self.reader.currentApp(at: kept) == nil, "nor does one that leads to nothing any more")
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
