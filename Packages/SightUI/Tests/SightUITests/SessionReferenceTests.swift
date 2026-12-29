// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// A session's page against reference images, in light and dark: B7 at 10:02 with its Files lane, with Increase
/// Contrast (X3), at the smallest window, with files not watched, with every row of the ledger, a bot's day with what
/// is not known, a session whose connections were read less far than now, one that could not be read again, one seen
/// with no system extension, and one that runs inside an app (views.md §5.2, §14.8). This guards against change only:
/// the lead compares each reference with its frame (B7, X3) when it is recorded. See `ReferenceImages`.
@MainActor
struct SessionReferenceTests {
    /// What a reference shows.
    @MainActor
    struct Shot {
        let page: AgentSessionPage
        var size = AgentsPreviewContent.first
        var showsAll = false
    }

    /// The first window's width, and high enough that every row of the ledger is in the image.
    static let tall = CGSize(width: AgentsPreviewContent.first.width, height: 800)

    static let shots: [String: Shot] = [
        "session-b7": Shot(page: SessionSamples.pageWatched),
        "session-b7-contrast": Shot(page: SessionSamples.pageWatched),
        "session-b7-minimum": Shot(page: SessionSamples.pageWatched, size: AgentsPreviewContent.minimum),
        "session-files-off": Shot(page: SessionSamples.page),
        "session-files-off-contrast": Shot(page: SessionSamples.page),
        "session-show-all": Shot(page: SessionSamples.page, size: tall, showsAll: true),
        "session-bot": Shot(page: SessionSamples.bot),
        "session-behind": Shot(page: SessionSamples.behind),
        "session-not-read-again": Shot(page: SessionSamples.notReadAgain),
        "session-sampled": Shot(page: SessionSamples.sampled, size: tall),
        "session-inside": Shot(page: SessionSamples.inTerminal, size: AgentsPreviewContent.minimum),
    ]

    nonisolated static let names = [
        "session-b7", "session-b7-contrast", "session-b7-minimum", "session-files-off", "session-files-off-contrast",
        "session-show-all", "session-bot", "session-behind", "session-not-read-again", "session-sampled",
        "session-inside",
    ]

    static func render(_ name: String, scheme: ColorScheme) throws -> CGImage {
        let shot = try #require(shots[name], "no reference is named \(name)")
        let view = SessionPreviewContent.content(shot.page, size: shot.size, showsAll: shot.showsAll)
        return try WindowCheck.image(of: view, scheme: scheme, increasedContrast: name.hasSuffix("-contrast"))
    }

    @Test func `the image with every row has room for the last one, the stopped one`() throws {
        let shot = try #require(Self.shots["session-show-all"])
        let view = SessionPreviewContent.content(shot.page, size: shot.size, showsAll: shot.showsAll)
        let rects = WindowCheck.rects(of: view)
        #expect(try #require(rects["row.13"]).maxY <= shot.size.height)
        #expect(try #require(rects["ledger"]).maxY <= shot.size.height)
    }

    @Test(
        .enabled(if: ReferenceImages.runs, Comment(rawValue: ReferenceImages.skipReason)),
        arguments: names, [ColorScheme.light, .dark]
    )
    func `the view still draws its reference`(name: String, scheme: ColorScheme) throws {
        try ReferenceImages.check(name, image: Self.render(name, scheme: scheme), scheme: scheme)
    }

    /// Whatever the references are, they are not blank: each draws something, and the two themes differ.
    @Test(arguments: names)
    func `each state draws something, differently in light and dark`(name: String) throws {
        let light = try #require(Pixels(Self.render(name, scheme: .light)))
        let dark = try #require(Pixels(Self.render(name, scheme: .dark)))
        #expect(!light.isUniform && !dark.isUniform)
        #expect(light.bytes != dark.bytes)
    }
}
