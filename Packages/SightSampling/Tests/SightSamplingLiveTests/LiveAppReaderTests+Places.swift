// SPDX-License-Identifier: Apache-2.0

import Foundation
import Security
import SightActorsCore
import SightCore
@testable import SightSamplingLive
import Testing

/// Places that are an app's though nobody can look at them, and one that is none though the check passes it.
extension LiveAppReaderTests {
    /// As in a folder that macOS keeps Sight out of. That Sight may not look is not that nothing is there: such a
    /// browser would leave the person with no list, and a copy of one would be left off it. What runs there runs under
    /// the path that a link leads to.
    @Test(arguments: ["the app itself", "a link to it", "a link to a folder above it"])
    func `an app where Sight may not look has its place, and no signature`(named: String) throws {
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
        #expect(Self.reader.defaultBrowser(named: url) == .app(expected))
        #expect(Self.reader.app(at: url) == expected)
        #expect(Self.reader.currentApp(at: ObservedString(url.path)) == expected)
        // A folder that is not called an app cannot be shown to be one.
        #expect(Self.reader.defaultBrowser(named: url.deletingPathExtension()) == .notOneApp)
    }

    /// Everything in such a folder is sealed as the app's own, another app too, and the strict check passes it so.
    @Test func `a folder with no Contents that is not called an app is no browser, though it passes`() throws {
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
        #expect(Self.answer(flat, checked: errSecSuccess) == .notOneApp)
    }
}
