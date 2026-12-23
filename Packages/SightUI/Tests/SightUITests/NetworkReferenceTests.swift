// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The Network section against reference images, in light and dark: B9's card at 1× in the first window's content area
/// with the sample day's destinations at 10:02, also with Increase Contrast, at the smallest window's width, where
/// First seen has left, the card with a row of every group and every status, and the texts that wrap at the smallest
/// width. This guards against change only: the lead compares each reference with its frame (B9) when it is recorded.
/// See `ReferenceImages`.
///
/// The images at the smallest width are as tall as their rows need, not 548, the smallest window's content: the rows
/// grew when texts began to wrap, and the last of them fell below the frame (`every reference shows every row`).
@MainActor
struct NetworkReferenceTests {
    /// One row of every group, then one of every status, as a ledger.
    static let kinds: NetworkLedger = {
        let statuses: [(NetworkStatus, String)] = [
            (.inScope, "In scope"), (.allowed, "Allowed"), (.new, "New"), (.noted, "Noted"), (.held, "Held"),
            (.stopped, "Stopped"), (.stoppedByYou, "Stopped by you"), (.seenOnly, "Seen only"),
        ]
        let rows = statuses.map { status, word in
            NetworkRow(
                id: NetworkRow.Identity("status.\(word)"), group: NetworkSamples.analytics, form: .service,
                title: NetworkSamples.cell("Sample"), detail: NetworkSamples.cell("Owner"),
                users: NetworkSamples.users([.agent], "Claude Code"), data: NetworkSamples.size("1 KB"),
                firstSeen: "Seen before", status: status, statusText: word
            )
        }
        return NetworkLedger(rows: NetworkSamples.kinds.rows + rows)
    }()

    /// The texts that wrap, at the smallest width (the fix round): a service whose owner gives way, three hosts that
    /// are never cut (the reviewer's of 59 characters, one of 68 that is all registrable domain, one of 163), a full
    /// IPv6 address, another account's bracketed address with its port and a title in words that wraps, and a second
    /// line in words.
    static let long: NetworkLedger = {
        let user = NetworkSamples.users([.agent], "Claude Code")
        let hosts = [
            ("host-wrapped", NetworkWrapTests.longHost, NetworkSamples.size("1.2 MB")),
            ("host-whole-domain", NetworkWrapTests.wholeDomainHost, NetworkSamples.size("40 KB")),
            ("host-very-long", NetworkWrapTests.veryLongHost, NetworkSamples.notKnown),
        ]
        let rows = [NetworkSamples.services[3]] + hosts.map { id, host, data in
            NetworkSamples.place(id, host, users: user, data: data)
        } + [
            NetworkSamples.Sample(
                id: "ipv6", group: NetworkSamples.unrecognized, title: NetworkWrapTests.ipv6, detail: nil,
                users: user, data: NetworkSamples.atLeast("999 bytes"), form: .place, titleContent: .address
            ).row,
            NetworkSamples.Sample(
                id: "another", group: NetworkSamples.unrecognized, title: "Another account on this Mac",
                detail: NetworkWrapTests.bracketed, users: NetworkSamples.users([], "Not known"),
                data: NetworkSamples.notKnown, form: .place, detailContent: .address, status: .seenOnly,
                statusText: "Seen only"
            ).row,
            NetworkSamples.browsersRow,
        ]
        return NetworkLedger(rows: rows)
    }()

    /// The first window's width and a height that holds every row of the kinds card.
    static let tall = CGSize(width: NetworkPreviewContent.first.width, height: 900)

    /// The smallest window's width and a height that holds every row of the sample day there.
    static let minimumTall = CGSize(width: NetworkPreviewContent.minimum.width, height: 600)

    /// The smallest window's width and a height that holds every row of the long texts there.
    static let longTall = CGSize(width: NetworkPreviewContent.minimum.width, height: 760)

    /// What a reference draws: its ledger and the size of its content area.
    static func parts(_ name: String) -> (ledger: NetworkLedger, size: CGSize) {
        switch name {
        case "network-1x-kinds": (kinds, tall)
        case "network-1x-long-minimum": (long, longTall)
        case "network-1x-minimum": (NetworkSamples.ledger, minimumTall)
        default: (NetworkSamples.ledger, NetworkPreviewContent.first)
        }
    }

    static func render(_ name: String, scheme: ColorScheme) throws -> CGImage {
        let (ledger, size) = parts(name)
        return try WindowCheck.image(
            of: NetworkPreviewContent.content(.ledger(ledger), size: size),
            scheme: scheme,
            increasedContrast: name.hasSuffix("-contrast")
        )
    }

    nonisolated static let names = [
        "network-1x", "network-1x-contrast", "network-1x-minimum", "network-1x-kinds", "network-1x-long-minimum",
    ]

    /// No reference is clipped: the card ends, with the content's bottom inset below it, inside the image. It runs
    /// on every macOS release, as the geometry checks do.
    @Test(arguments: names)
    func `every reference shows every row`(name: String) throws {
        let (ledger, size) = Self.parts(name)
        let rects = WindowCheck.rects(of: NetworkPreviewContent.content(.ledger(ledger), size: size))
        let card = try #require(rects["card"])
        let last = try #require(rects["row.\(ledger.rows.count - 1)"])
        #expect(abs(card.maxY - last.maxY) <= 0.5, "the card ends with its last row")
        #expect(card.maxY + 20 <= size.height, "\(name): the card ends at \(card.maxY) of \(size.height)")
    }

    @Test(
        .enabled(if: ReferenceImages.runs, Comment(rawValue: ReferenceImages.skipReason)),
        arguments: names, [ColorScheme.light, .dark]
    )
    func `the view still draws its reference`(name: String, scheme: ColorScheme) throws {
        try ReferenceImages.check(name, image: Self.render(name, scheme: scheme), scheme: scheme)
    }

    /// F4's Unavailable as the frame words it, without the "Turn on" that nothing is behind yet.
    @Test(
        .enabled(if: ReferenceImages.runs, Comment(rawValue: ReferenceImages.skipReason)),
        arguments: [ColorScheme.light, .dark]
    )
    func `the unavailable state still draws its reference`(scheme: ColorScheme) throws {
        let view = NetworkPreviewContent.content(.unavailable(NetworkSamples.unavailableFramed))
        try ReferenceImages.check(
            "network-unavailable", image: WindowCheck.image(of: view, scheme: scheme), scheme: scheme
        )
    }
}
