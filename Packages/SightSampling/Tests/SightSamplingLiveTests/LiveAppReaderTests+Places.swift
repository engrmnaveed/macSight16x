// SPDX-License-Identifier: Apache-2.0

import Foundation
import Security
import SightActorsCore
import SightCore
@testable import SightSamplingLive
import Testing

/// Places that are an app's though nobody can look at them, or say who signed what is there, and one that is none
/// though the check passes it.
extension LiveAppReaderTests {
    /// What is at the place of an app's own program.
    enum Program: CaseIterable {
        /// While it is being written: nothing in the file yet, the first of it, and a half. Or no file for a moment.
        case empty, begun, half, missing
        /// Nobody signed it.
        case unsigned
    }

    /// The system gives one status for a program that nobody signed, for a file with nothing in it, for one that ends
    /// before the first of its halves, and for none at all (macOS 27.2). So nothing tells a build of the person's own
    /// from a browser that is being updated, and none of them is called nobody's (docs/engineering/store.md §19.1).
    @Test(arguments: Program.allCases)
    func `an app whose program has no signature to read has its place, and counts as unread`(
        program: Program
    ) async throws {
        let made = try MadeBundle()
        defer { made.remove() }
        let whole = try Data(contentsOf: made.program)
        try FileManager.default.removeItem(at: made.program)
        switch program {
        case .empty: try Data().write(to: made.program)
        case .begun: try whole.prefix(1024).write(to: made.program)
        case .half: try whole.prefix(whole.count / 2).write(to: made.program)
        case .missing: break
        case .unsigned:
            try whole.write(to: made.program)
            guard try ChildProcess(AdHocCopy.signer, ["--remove-signature", made.program.path]).exitStatus() == 0 else {
                try Test.cancel("A signature could not be taken off here")
            }
        }
        let place = try #require(AppPlace(made.url)?.path)
        for app in await [Self.reader.app(at: made.url), Self.reader.currentApp(at: ObservedString(place))] {
            #expect(app?.place == ObservedString(place))
            #expect(app != nil && app?.signing == nil)
        }
    }

    /// The system says nothing of its signature then (100062 on macOS 27.2), and anybody can make such a link. The
    /// signature is there to be read, and names no team.
    @Test func `an app whose Info.plist is a link is no app that cannot be read`() async throws {
        let made = try MadeBundle()
        defer { made.remove() }
        let properties = made.url.appending(path: "Contents/Info.plist")
        let moved = made.folder.appending(path: "Moved")
        try FileManager.default.moveItem(at: properties, to: moved)
        try FileManager.default.createSymbolicLink(at: properties, withDestinationURL: moved)
        let signing = try #require(await Self.reader.app(at: made.url)?.signing)
        #expect(signing.signingIdentifier == ObservedString("com.example.app") && signing.teamIdentifier == nil)
        #expect(signing.validity != .anchoredToApple && signing.validity != .validWithoutAppleAnchor)
    }

    /// As in a folder that macOS keeps Sight out of. That Sight may not look is not that nothing is there: such a
    /// browser would leave the person with no list, and a copy of one would be left off it. What runs there runs under
    /// the path that a link leads to.
    @Test(arguments: ["the app itself", "a link to it", "a link to a folder above it"])
    func `an app where Sight may not look has its place, and no signature`(named: String) async throws {
        let made = try MadeBundle()
        defer { made.remove() }
        let files = FileManager.default
        let (closed, link) = (made.folder.appending(path: "Closed"), made.folder.appending(path: "Link.app"))
        let app = closed.appending(path: "Inner/Example App.app")
        try files.createDirectory(at: app.deletingLastPathComponent(), withIntermediateDirectories: true)
        try files.moveItem(at: made.url, to: app)
        let place = try #require(AppPlace(app)?.path)
        let url: URL
        switch named {
        case "a link to it":
            try files.createSymbolicLink(at: link, withDestinationURL: app)
            url = link
        case "a link to a folder above it":
            try files.createSymbolicLink(at: link, withDestinationURL: closed)
            url = link.appending(path: "Inner/Example App.app")
        default:
            url = app
        }
        try files.setAttributes([.posixPermissions: 0], ofItemAtPath: closed.path)
        defer { try? files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: closed.path) }

        let expected = InstalledApp(
            place: ObservedString(place), name: ObservedString("Example App"), program: ObservedString(place),
            signing: nil
        )
        #expect(await Self.reader.defaultBrowser(named: url) == .app(expected))
        #expect(await Self.reader.app(at: url) == expected)
        #expect(await Self.reader.currentApp(at: ObservedString(url.path)) == expected)
        // A folder that is not called an app cannot be shown to be one, and nobody can say that it is gone.
        #expect(await Self.reader.defaultBrowser(named: app.deletingPathExtension()) == .notOneApp)
    }

    /// Everything in such a folder is sealed as the app's own, another app too, and the strict check passes it so.
    @Test func `a folder with no Contents that is not called an app is no browser, though it passes`() async throws {
        let made = try MadeBundle()
        defer { made.remove() }
        let flat = made.folder.appending(path: "Example Web")
        try FileManager.default.createDirectory(at: flat, withIntermediateDirectories: false)
        for part in ["MacOS/Example App", "Info.plist"] {
            let file = made.url.appending(path: "Contents/" + part)
            try FileManager.default.moveItem(at: file, to: flat.appending(path: file.lastPathComponent))
        }
        guard AdHocCopy.sign(flat.path, identifier: "com.example.app") else {
            try Test.cancel("An app could not be signed ad hoc here")
        }
        let read = AppleAnchorCheck.app(at: flat, checking: .everything) { _, _, _ in errSecSuccess }
        #expect(read?.passedStrictCheck == true)
        #expect(await Self.answer(flat, checked: errSecSuccess) == .notOneApp)
    }
}
