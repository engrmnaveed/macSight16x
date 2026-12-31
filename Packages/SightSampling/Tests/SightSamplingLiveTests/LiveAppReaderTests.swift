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
    static let reader = LiveAppReader()

    @Test func `an app is read with its name, its own program and its signature`() async throws {
        let made = try MadeBundle()
        defer { made.remove() }
        let app = try #require(await Self.reader.app(at: made.url))
        #expect(app.name == ObservedString("Made Up"))
        #expect(app.program.untrusted == app.place.untrusted + "/Contents/MacOS/Example App")
        let signing = try #require(app.signing)
        #expect(signing.signingIdentifier == ObservedString("com.example.app"))
        #expect(signing.validity == .validWithoutAppleAnchor)
        #expect(signing.isAdHoc && !signing.isPlatformBinary && signing.teamIdentifier == nil)
        #expect(await Self.reader.defaultBrowser(named: made.url) == .app(app))
        let now = try #require(await Self.reader.currentApp(at: app.place))
        #expect(now.place == app.place && now.program == app.program && now.signing == app.signing)
        #expect(now.name == ObservedString("Example App"), "the folder's: what it calls itself is not asked for")
        made.remove()
        #expect(await Self.reader.currentApp(at: app.place) == nil)
        #expect(await Self.reader.app(at: made.url) == nil)
    }

    /// The person's default browser is on the list wherever macOS says it is. Were there no app in place of one that
    /// cannot be read, it would be taken for macOS having named none, and where the browser connects would be stored.
    @Test(arguments: ["its program may be run and not read", "nothing is in it"])
    func `an app that cannot be read has its place, and no signature`(state: String) async throws {
        let made = try MadeBundle()
        defer { made.remove() }
        let place = try #require(AppPlace(made.url)?.path)
        if state == "nothing is in it" {
            try FileManager.default.removeItem(at: made.url.appending(path: "Contents"))
        } else {
            try FileManager.default.setAttributes([.posixPermissions: 0o111], ofItemAtPath: made.program.path)
        }
        let app = try #require(await Self.reader.app(at: made.url))
        #expect(app.place == ObservedString(place))
        #expect(app.name == ObservedString("Example App"))
        #expect(app.signing == nil)
        #expect(await Self.reader.defaultBrowser(named: made.url) == .app(app))
        #expect(await Self.reader.currentApp(at: app.place) == app)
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
    static func answer(_ url: URL, checked status: OSStatus) async -> DefaultBrowser {
        let reader = LiveAppReader(checks: .shared) { url, extent in
            AppleAnchorCheck.app(at: url, checking: extent) { _, _, _ in status }
        }
        return await reader.defaultBrowser(named: url)
    }

    /// Its place is spelled as it was while the app was there, so that whoever keeps places can find it.
    @Test func `macOS names no default browser, or one that was deleted`() async throws {
        let made = try MadeBundle()
        defer { made.remove() }
        #expect(await Self.reader.defaultBrowser(named: nil) == .notNamed)
        let place = try #require(await Self.reader.app(at: made.url)).place
        let above = made.folder.appending(path: "Above")
        try FileManager.default.createSymbolicLink(at: above, withDestinationURL: made.folder)
        try FileManager.default.removeItem(at: made.url)
        for url in [made.url, made.url.appending(path: "/"), above.appending(path: "Example App.app")] {
            #expect(await Self.reader.defaultBrowser(named: url) == .gone(place))
        }
        made.remove()
        #expect(await Self.reader.defaultBrowser(named: made.url) == .gone(place), "its parent folder is gone too")
    }

    /// Nobody can say what ran there: under a link's own path nothing does.
    @Test func `a link that leads to no app is no browser that was deleted`() async throws {
        let made = try MadeBundle()
        defer { made.remove() }
        let gone = made.folder.appending(path: "Gone.app")
        let (link, round) = (made.folder.appending(path: "Named.app"), made.folder.appending(path: "Round.app"))
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: gone)
        #expect(await Self.reader.defaultBrowser(named: link) == .notOneApp, "a link that leads to nothing")
        #expect(await Self.reader.defaultBrowser(named: link.appending(path: "Inner.app")) == .notOneApp)
        try FileManager.default.createSymbolicLink(at: round, withDestinationURL: round)
        #expect(await Self.reader.defaultBrowser(named: round) == .notOneApp, "one that leads to itself")
    }

    /// Its programs run under the path of the app, and nothing runs under the link's.
    @Test func `a default browser that is reached by a link is where the link leads`() async throws {
        let made = try MadeBundle()
        defer { made.remove() }
        let link = made.folder.appending(path: "Named.app")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: made.url)
        let app = try #require(await Self.reader.app(at: made.url))
        #expect(await Self.reader.defaultBrowser(named: link) == .app(app))
    }

    /// The folder's place would stand for the app that lies in it, and for any other that comes to lie there. The
    /// link's would stand for nothing that runs, and nobody would be told that the browser is off the list.
    @Test func `a folder with another app in it is no default browser, nor is a link to one`() async throws {
        let made = try MadeBundle()
        defer { made.remove() }
        #expect(await Self.reader.defaultBrowser(named: made.folder) == .notOneApp)
        let link = FileManager.default.temporaryDirectory.appending(path: "sight-named-\(UUID().uuidString).app")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: made.folder)
        defer { try? FileManager.default.removeItem(at: link) }
        #expect(await Self.reader.defaultBrowser(named: link) == .notOneApp)
    }

    @Test func `a folder that passes the strict check is the browser, by a link too`() async throws {
        let made = try MadeBundle()
        defer { made.remove() }
        let (folder, link) = try Self.linked(made)
        let place = try #require(AppPlace(folder)?.path)
        for url in [folder, link] {
            guard case let .app(app) = await Self.answer(url, checked: errSecSuccess) else {
                Issue.record("It was not taken for an app")
                return
            }
            #expect(app.place == ObservedString(place), "never the link's own place")
            #expect(app.program == ObservedString(place + "/Contents/MacOS/Example App"))
            #expect(app.name == ObservedString("Made Up"))
            #expect(app.signing?.validity == .anchoredToApple)
        }
        // Such a place stays on the list, and who signs there is asked again each time: here nobody Sight can tell.
        let now = try #require(await Self.reader.currentApp(at: ObservedString(place)))
        #expect(now.place == ObservedString(place) && now.signing?.isAdHoc == true)
    }

    @Test func `a folder that fails the strict check is no browser, by a link neither`() async throws {
        let made = try MadeBundle()
        defer { made.remove() }
        let (folder, link) = try Self.linked(made)
        for url in [folder, link] {
            // Something lies beside it; a file was changed; the check gave no answer; no team signed it, and then the
            // check says nothing of what lies beside it.
            for status in [errSecCSUnsealedAppRoot, errSecCSBadResource, errSecCSInternalError, errSecCSReqFailed] {
                #expect(await Self.answer(url, checked: status) == .notOneApp)
            }
            #expect(await Self.reader.defaultBrowser(named: url) == .notOneApp, "as the system itself answers")
        }
    }

    /// Its programs would be covered by macOS's signature, and only macOS can say where those are.
    @Test func `a folder that says it is part of macOS is no default browser`() async throws {
        let made = try MadeBundle(signedAs: nil)
        defer { made.remove() }
        let folder = made.folder.appending(path: "Example Web")
        try FileManager.default.moveItem(at: made.url, to: folder)
        #expect(await Self.answer(folder, checked: errSecSuccess) == .notOneApp)
    }

    // MARK: - Where an app is now

    /// What runs there runs under the path that the link leads to.
    @Test(arguments: ["the app", "a folder above it"])
    func `the place of an app is followed through a link that stands there now`(link: String) async throws {
        let made = try MadeBundle()
        defer { made.remove() }
        let files = FileManager.default
        let (old, new) = (made.folder.appending(path: "Old"), made.folder.appending(path: "New"))
        try files.createDirectory(at: old, withIntermediateDirectories: true)
        let app = old.appending(path: "Example App.app")
        try files.moveItem(at: made.url, to: app)
        let kept = try #require(await Self.reader.app(at: app)).place
        if link == "the app" {
            try files.createDirectory(at: new, withIntermediateDirectories: true)
            try files.moveItem(at: app, to: new.appending(path: "Example App.app"))
            try files.createSymbolicLink(at: app, withDestinationURL: new.appending(path: "Example App.app"))
        } else {
            try files.moveItem(at: old, to: new)
            try files.createSymbolicLink(at: old, withDestinationURL: new)
        }
        let now = try #require(await Self.reader.currentApp(at: kept))
        #expect(now.place != kept)
        let there = try #require(await Self.reader.app(at: new.appending(path: "Example App.app")))
        #expect(now.place == there.place && there.signing != nil)
        #expect(now.signing == nil && now.program == now.place, "of what a link leads to, nothing is read but where")
    }

    /// Its place on the list would stand for every app in it.
    @Test func `a link to a folder that is no app leads nowhere`() async throws {
        let made = try MadeBundle()
        defer { made.remove() }
        let kept = try #require(await Self.reader.app(at: made.url)).place
        let folder = made.folder.appending(path: "Apps")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: made.url, to: folder.appending(path: "Example App.app"))
        try FileManager.default.createSymbolicLink(at: made.url, withDestinationURL: folder)
        #expect(await Self.reader.currentApp(at: kept) == nil)
        try FileManager.default.removeItem(at: folder)
        #expect(await Self.reader.currentApp(at: kept) == nil, "nor does one that leads to nothing any more")
        #expect(await Self.reader.app(at: made.url) == nil)
    }

    /// A list of browsers compares the two byte for byte. Were they spelled in two ways, no helper would be found in
    /// its app. The temporary folder has a spelling of its own that no process has.
    @Test func `an app's place and program are spelled as a running program's path is`() async throws {
        let made = try MadeBundle()
        defer { made.remove() }
        let link = made.folder.appending(path: "Link.app")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: made.url)
        let app = try #require(await Self.reader.app(at: made.url))
        #expect(await Self.reader.app(at: link) == app)
        #expect(await Self.reader.app(at: made.url.appending(path: "/")) == app)

        let child = try ChildProcess(link.path + "/Contents/MacOS/Example App", [ChildProcess.outlastingTheTest])
        defer { child.stop() }
        try await child.waitUntilRead("the child runs the app's program") { $0.executablePath == .known(app.program) }
    }

    /// The name comes from there, so it is looked at beside the app's own program.
    @Test func `an app that says something else of itself than what was signed is not valid`() async throws {
        let made = try MadeBundle()
        defer { made.remove() }
        let path = made.url.appending(path: "Contents/Info.plist")
        let text = try String(contentsOf: path, encoding: .utf8).replacing("Made Up", with: "Another")
        try made.write("Contents/Info.plist", text)
        #expect(await Self.reader.app(at: made.url)?.signing?.validity == .invalid)
    }

    /// Anyone can put somebody else's signed program into an app of their own. The answer is about that program, and
    /// says nothing of who made the app or of what else is in it. The system answers here by itself: with the app's
    /// other files looked at, this one is not valid.
    @Test func `an app is read with the signature of its own program, whoever put that there`() async throws {
        let made = try MadeBundle(signedAs: nil)
        defer { made.remove() }
        let signing = try #require(await Self.reader.app(at: made.url)?.signing)
        #expect(signing.isPartOfMacOS && signing.signingIdentifier != ObservedString("com.example.app"))
    }

    @Test func `a folder that is not called an app is none, whatever is in it`() async throws {
        let made = try MadeBundle()
        defer { made.remove() }
        #expect(await Self.reader.app(at: made.folder) == nil)
        let plain = made.folder.appending(path: "Example App")
        try FileManager.default.moveItem(at: made.url, to: plain)
        #expect(await Self.reader.app(at: plain) == nil)
    }

    /// Without the first flag, validation may check revocation and notarization online (hard rule 6). With the second,
    /// no file is read but the app's program and its `Info.plist`; the third finds what lies beside an app.
    @Test(arguments: [
        (AppleAnchorCheck.Extent.ownProgram, kSecCSDoNotValidateResources), (.everything, kSecCSStrictValidate),
    ])
    func `an app is checked against the fixed requirement, as far as was asked, and with no network`(
        extent: AppleAnchorCheck.Extent,
        flag: UInt32
    ) throws {
        let made = try MadeBundle()
        defer { made.remove() }
        var asked: [String?] = []
        let answer = { (status: OSStatus) in
            AppleAnchorCheck.app(at: made.url, checking: extent) { _, flags, requirement in
                var text: CFString?
                _ = SecRequirementCopyString(requirement, [], &text)
                asked.append(text as String?)
                #expect(flags == [.noNetworkAccess, SecCSFlags(rawValue: flag)])
                return status
            }
        }
        let passed = try #require(answer(errSecSuccess))
        #expect(passed.signature?.validity == .anchoredToApple)
        #expect(passed.passedStrictCheck == (extent == .everything), "nothing is said of what was not looked at")
        #expect(asked == ["anchor apple generic"], "it says nothing of being part of macOS, so that is not asked")
        for refusal in [errSecCSUnsealedAppRoot, errSecCSWeakResourceRules, errSecCSInternalError] {
            let unanswered = try #require(answer(refusal))
            #expect(unanswered.signature == nil && unanswered.program != nil, "it has a place all the same")
        }
    }

    /// One that carries the flag of macOS's own programs.
    @Test func `an app that says it is part of macOS is asked about twice`() throws {
        let made = try MadeBundle(signedAs: nil)
        defer { made.remove() }
        var asked: [String?] = []
        let app = AppleAnchorCheck.app(at: made.url) { _, _, requirement in
            var text: CFString?
            _ = SecRequirementCopyString(requirement, [], &text)
            asked.append(text as String?)
            return errSecSuccess
        }
        #expect(asked == ["anchor apple generic", "anchor apple"])
        #expect(app?.signature?.isPlatformBinary == true)
    }
}
