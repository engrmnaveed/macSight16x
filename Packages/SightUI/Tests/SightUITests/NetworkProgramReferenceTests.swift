// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// A day of addresses by program against reference images, in light and dark (views.md §15.9): the page of the sampled
/// sample day at the first window's width and at the smallest, and the card alone with every kind of row, one of them
/// open. No frame draws this card, so a picture says only what was recorded (`ReferenceImages`).
@MainActor
struct NetworkProgramReferenceTests {
    /// Every kind of row at once: one that is open and still leaves some out, one that is closed, one with an address
    /// and what is not kept, a browser, a name and an address that need a whole line, and what never left this Mac.
    static let kinds = NetworkPrograms(
        rows: [
            NetworkSamples.program(
                "open", .agent, "Claude Code", title: "At least 120 addresses",
                addresses: (1 ... 6).map { "203.0.113.\($0)" }, moreWhenClosed: "118 more addresses",
                moreWhenOpened: "114 more addresses", notes: ["1 connection went to a place Sight doesn't keep."]
            ),
            NetworkSamples.program(
                "closed", .bot, "OpenClaw", title: "4 addresses", addresses: (1 ... 4).map { "192.0.2.\($0)" },
                moreWhenClosed: "2 more addresses", lastSeen: "12:59\u{202F}PM"
            ),
            NetworkSamples.program(
                "long", .other, "A program left over from Claude Code's session", title: "2 addresses",
                addresses: [NetworkWrapTests.ipv6, "198.51.100.10"], lastSeen: "9:31\u{202F}AM"
            ),
            NetworkSamples.programs.rows[9],
        ],
        thisMac: NetworkThisMacRow(
            title: "This Mac only", users: NetworkSamples.cell("Claude Code, Mail, and 3 more"), lastSeen: "Now"
        )
    )

    /// The names of the references.
    nonisolated static let names = ["network-programs", "network-programs-minimum", "network-programs-kinds"]

    static func view(_ name: String) -> AnyView {
        switch name {
        case "network-programs":
            AnyView(page(width: NetworkPreviewContent.first.width))
        case "network-programs-minimum":
            AnyView(page(width: NetworkPreviewContent.minimum.width))
        default:
            AnyView(NetworkPreviewContent.programs(
                kinds, width: 704, open: [kinds.rows[0]],
                fold: NetworkFold(words: "16 more apps.", showAll: "Show all 28"),
                notListed: ["And at least 3 more places of another account, not listed here."]
            ))
        }
    }

    /// A height that holds the whole page of the sampled day at both widths. The page scrolls in the window.
    static let height: CGFloat = 1004

    private static func page(width: CGFloat) -> some View {
        NetworkPreviewContent.content(NetworkSamples.sampledDay, size: CGSize(width: width, height: height))
    }

    /// No reference is clipped. It runs on every macOS release, as the geometry checks do.
    @Test func `each page is whole in its reference`() {
        for name in Self.names.prefix(2) {
            let rects = WindowCheck.rects(of: Self.view(name))
                .filter { !["content", "detail", "detail.line"].contains($0.key) }
            let end = rects.values.map(\.maxY).max() ?? .infinity
            #expect(end + 20 <= Self.height && rects["thisMac"] != nil, "\(name) ends at \(end)")
        }
    }

    @Test(
        .enabled(if: ReferenceImages.runs, Comment(rawValue: ReferenceImages.skipReason)),
        arguments: names, [ColorScheme.light, .dark]
    )
    func `the card still draws its reference`(name: String, scheme: ColorScheme) throws {
        try ReferenceImages.check(name, image: WindowCheck.image(of: Self.view(name), scheme: scheme), scheme: scheme)
    }
}
