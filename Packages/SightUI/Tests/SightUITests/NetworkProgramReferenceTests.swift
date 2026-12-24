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
    /// A program with addresses of a local network, one of them too long for the words beside it at the smallest width.
    static let local = NetworkProgramRow(
        id: NetworkRow.Identity("local"), actor: .other, name: NetworkSamples.named("Mail"), title: "3 addresses",
        lines: [
            ("192.168.1.20", "On a private network"),
            ("fe80:0000:0000:0000:1c2a:33ff:fe44:5566", "On a local network"), ("198.51.100.10", nil),
        ].map { .init(text: NetworkSamples.cell($0, style: .data), content: .address, network: $1) },
        lastSeen: "Now"
    )

    /// Every kind of row at once: one that is open and still leaves some out, one that is closed, one with an address
    /// and what is not kept, a browser, a name and an address that need a whole line, addresses of a local network, and
    /// what never left this Mac.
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
            local, NetworkSamples.programs.rows[9],
        ],
        thisMac: NetworkThisMacRow(
            title: "This Mac only", users: usersOfThisMac,
            spoken: "Claude Code, Mail, and 3 more connected to a program on this Mac.", lastSeen: "Now"
        )
    )

    /// "Claude Code, Mail, and 3 more", each name set apart.
    private static var usersOfThisMac: ActivityCellText {
        let words = "Claude Code, Mail, and 3 more"
        return ActivityCellText(text: words, names: [0 ..< 11, 13 ..< 17], spoken: words)
    }

    /// The names of the references.
    nonisolated static let names = [
        "network-programs", "network-programs-minimum", "network-programs-kinds", "network-programs-loading",
    ]

    static func view(_ name: String) -> AnyView {
        switch name {
        case "network-programs":
            AnyView(page(width: NetworkPreviewContent.first.width))
        case "network-programs-minimum":
            AnyView(page(width: NetworkPreviewContent.minimum.width))
        case "network-programs-loading":
            AnyView(NetworkPreviewContent.content(nil, loading: .byProgram))
        default:
            AnyView(NetworkPreviewContent.programs(
                kinds, width: 704, open: [kinds.rows[0]],
                // As the model counts: the programs above it and these are all there are (`ProgramFoldTests`).
                fold: NetworkFold(words: "16 more apps.", showAll: "Show all \(kinds.rows.count + 16)"),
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
