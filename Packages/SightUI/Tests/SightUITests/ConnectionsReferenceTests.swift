// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The connections list and the inspector against reference images, in light and dark (views.md §15.8): B10's hold in
/// the first window's content area, also with Increase Contrast, with a "?" open and at the smallest window, where the
/// list is one column; a connection for each state of the pane; the longest texts at the smallest width; and the list
/// alone with every kind of row. This guards against change only: the lead compares each reference with its frame
/// (B10) when it is recorded. See `ReferenceImages`.
@MainActor
struct ConnectionsReferenceTests {
    /// What a reference draws: the connection in the pane, the "?" open, and the size of the content area.
    @MainActor
    struct Parts {
        var connection: InspectedConnection? = ConnectionSamples.hold
        var list: ConnectionList?
        var openHelp: InspectedFact.Kind?
        var size = ConnectionPreviewContent.first
    }

    /// The smallest window's width and a height that holds the longest texts there, which scroll in the window.
    static let longTall = CGSize(width: ConnectionPreviewContent.minimum.width, height: 1200)

    /// What each reference draws, where it is not B10's own connection in the first window.
    private static let drawn: [String: Parts] = [
        "connections-b10-question": Parts(openHelp: .pid),
        "connections-b10-minimum": Parts(size: ConnectionPreviewContent.minimum),
        "connections-held": Parts(connection: ConnectionSamples.waiting),
        "connections-known": Parts(connection: ConnectionSamples.known),
        "connections-not-known": Parts(connection: ConnectionSamples.notKnown),
        "connections-name-hidden": Parts(connection: ConnectionSamples.nameHidden),
        "connections-another-account": Parts(connection: ConnectionSamples.anotherAccount),
        "connections-this-mac": Parts(connection: ConnectionSamples.thisMac),
        "connections-long-minimum": Parts(connection: ConnectionSamples.long, size: longTall),
        "connections-list": Parts(connection: nil, list: ConnectionSamples.everyKind),
    ]

    static func parts(_ name: String) -> Parts {
        drawn[name] ?? Parts()
    }

    static func view(_ name: String) -> some View {
        let parts = parts(name)
        return ConnectionPreviewContent.content(
            parts.connection, list: parts.list, openHelp: parts.openHelp, size: parts.size
        )
    }

    static func render(
        _ name: String,
        scheme: ColorScheme,
        drawing: ReferenceImages.Drawing = .gpu
    ) throws -> CGImage {
        try WindowCheck.image(
            of: view(name), scheme: scheme, increasedContrast: name.hasSuffix("-contrast"), drawing: drawing
        )
    }

    nonisolated static let names = [
        "connections-b10", "connections-b10-contrast", "connections-b10-question", "connections-b10-minimum",
        "connections-held", "connections-known", "connections-not-known", "connections-name-hidden",
        "connections-another-account", "connections-this-mac", "connections-long-minimum", "connections-list",
    ]

    /// No reference is clipped: the list ends and the pane's content ends inside the image. It runs on every macOS
    /// release, as the geometry checks do.
    @Test(arguments: names)
    func `every reference shows the whole list and the whole pane`(name: String) throws {
        let parts = Self.parts(name)
        let rects = WindowCheck.rects(of: Self.view(name))
        let caption = try #require(rects["list.caption"])
        #expect(caption.maxY + 20 <= parts.size.height, "the list ends at \(caption.maxY)")
        #expect((rects["pane"] != nil) == (parts.connection != nil))
        if let pane = rects["pane.content"] {
            #expect(pane.maxY <= parts.size.height, "the pane ends at \(pane.maxY) of \(parts.size.height)")
        }
    }

    @Test(
        .enabled(if: ReferenceImages.runs, Comment(rawValue: ReferenceImages.skipReason)),
        arguments: names, [ColorScheme.light, .dark]
    )
    func `the view still draws its reference`(name: String, scheme: ColorScheme) throws {
        try ReferenceImages.check(name, image: Self.render(name, scheme: scheme), scheme: scheme)
    }

    /// Nothing in the list or the pane depends on the time, an animation, the pointer or a load that ends later. Drawn
    /// by Core Graphics, as the window's parts are (`WindowReferenceTests`).
    @Test(arguments: ["connections-b10-question", "connections-list"], [ColorScheme.light, .dark])
    func `drawing the same view twice gives the same pixels`(name: String, scheme: ColorScheme) throws {
        let first = try Self.render(name, scheme: scheme, drawing: .coreGraphics)
        let second = try Self.render(name, scheme: scheme, drawing: .coreGraphics)
        let comparison = Comparison(first, second)
        #expect(try !#require(Pixels(first)).isUniform, "nothing was drawn")
        #expect(comparison.sameSize)
        #expect(comparison.largestDifference == 0)
    }
}
