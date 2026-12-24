// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The Network section against reference images, in light and dark: B9 at 1× at the first window's width with the
/// sample day at 10:02, also with Increase Contrast and at the smallest window's width, where First seen has left; the
/// card alone with a row of every group and every status, and with the texts that wrap at the smallest width; and F4's
/// states. This guards against change only: the lead compares each reference with its frame (B9, F4) when it is
/// recorded. See `ReferenceImages`.
///
/// An image is as tall as its page needs where that is more than the window's content, since the page scrolls there
/// (`every reference shows its whole page`).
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

    /// The smallest window's width and a height that holds the whole page of the sample day there.
    static let minimumTall = CGSize(width: NetworkPreviewContent.minimum.width, height: 820)

    /// The smallest window's width and a height that holds every row of the long texts there.
    static let longTall = CGSize(width: NetworkPreviewContent.minimum.width, height: 760)

    /// The first window's width and a height that holds the sample day, under a banner too: 26 points more than the
    /// first window shows of it without one.
    static let dayTall = CGSize(width: NetworkPreviewContent.first.width, height: 790)

    /// What a reference draws: its page and the size of its content area.
    static func parts(_ name: String) -> (page: NetworkPage?, size: CGSize) {
        let first = NetworkPreviewContent.first
        return switch name {
        case "network-1x-kinds": (NetworkSamples.card(kinds), tall)
        case "network-1x-long-minimum": (NetworkSamples.card(long), longTall)
        case "network-1x-minimum": (NetworkSamples.day, minimumTall)
        case "network-loading": (nil, first)
        case "network-empty": (.empty(NetworkSamples.empty), first)
        case "network-empty-missed": (.empty(NetworkSamples.emptyWithGaps), first)
        case "network-little": (NetworkSamples.little, first)
        case "network-offline": (NetworkSamples.dayOffline, dayTall)
        case "network-unavailable": (.unavailable(NetworkSamples.unavailableFramed), first)
        default: (NetworkSamples.day, dayTall)
        }
    }

    static func render(_ name: String, scheme: ColorScheme) throws -> CGImage {
        let (page, size) = parts(name)
        return try WindowCheck.image(
            of: NetworkPreviewContent.content(page, size: size),
            scheme: scheme,
            increasedContrast: name.hasSuffix("-contrast")
        )
    }

    /// B9's and the card's.
    nonisolated static let names = [
        "network-1x", "network-1x-contrast", "network-1x-minimum", "network-1x-kinds", "network-1x-long-minimum",
    ]

    /// F4's states. Unavailable is drawn without the "Turn on" that nothing is behind yet.
    nonisolated static let states = [
        "network-loading", "network-empty", "network-empty-missed", "network-little", "network-offline",
        "network-unavailable",
    ]

    /// No reference is clipped: whatever it draws ends, with the content's bottom inset below it, inside the image. It
    /// runs on every macOS release, as the geometry checks do.
    @Test(arguments: names + states)
    func `every reference shows its whole page`(name: String) {
        let (page, size) = Self.parts(name)
        let rects = WindowCheck.rects(of: NetworkPreviewContent.content(page, size: size))
            .filter { !["content", "detail", "detail.line"].contains($0.key) }
        let end = rects.values.map(\.maxY).max() ?? .infinity
        #expect(end + 20 <= size.height, "\(name) ends at \(end) of \(size.height)")
        if case let .list(list) = page, case let .byPlace(ledger) = list.card {
            #expect(rects["row.\(ledger.rows.count - 1)"] != nil, "\(name): the last row")
        }
    }

    @Test(
        .enabled(if: ReferenceImages.runs, Comment(rawValue: ReferenceImages.skipReason)),
        arguments: names + states, [ColorScheme.light, .dark]
    )
    func `the view still draws its reference`(name: String, scheme: ColorScheme) throws {
        try ReferenceImages.check(name, image: Self.render(name, scheme: scheme), scheme: scheme)
    }
}
