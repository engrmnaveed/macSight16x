// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The Network section against reference images, in light and dark: B9's card at 1× in the first window's content area
/// with the sample day's destinations at 10:02, also with Increase Contrast, at the smallest window, where First seen
/// has left, and the card with a row of every group and every status. This guards against change only: the lead
/// compares each reference with its frame (B9) when it is recorded. See `ReferenceImages`.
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

    /// The texts that wrap or are cut, at the smallest window (the fix round): a service whose owner gives way, a host
    /// that wraps onto three lines, one past four lines that is cut at its head, a full IPv6 address that is never
    /// cut, another account's bracketed address with its port, a title in words that wraps, and a second line in words.
    static let long: NetworkLedger = {
        let host = NetworkWrapTests.longHost
        let user = NetworkSamples.users([.agent], "Claude Code")
        let rows = [
            NetworkSamples.services[3],
            NetworkSamples.place("host-wrapped", host, users: user, data: NetworkSamples.size("1.2 MB")),
            NetworkSamples.place("host-cut", NetworkWrapTests.veryLongHost, users: user, data: NetworkSamples.notKnown),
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

    static func render(_ name: String, scheme: ColorScheme) throws -> CGImage {
        let ledger = switch name {
        case "network-1x-kinds": kinds
        case "network-1x-long-minimum": long
        default: NetworkSamples.ledger
        }
        let size = name.hasSuffix("-minimum") ? NetworkPreviewContent.minimum : NetworkPreviewContent.first
        return try WindowCheck.image(
            of: NetworkPreviewContent.content(.ledger(ledger), size: name == "network-1x-kinds" ? tall : size),
            scheme: scheme,
            increasedContrast: name.hasSuffix("-contrast")
        )
    }

    /// The first window's width and a height that holds every row of the kinds card.
    static let tall = CGSize(width: NetworkPreviewContent.first.width, height: 820)

    nonisolated static let names = [
        "network-1x", "network-1x-contrast", "network-1x-minimum", "network-1x-kinds", "network-1x-long-minimum",
    ]

    @Test(
        .enabled(if: ReferenceImages.runs, Comment(rawValue: ReferenceImages.skipReason)),
        arguments: names, [ColorScheme.light, .dark]
    )
    func `the view still draws its reference`(name: String, scheme: ColorScheme) throws {
        try ReferenceImages.check(name, image: Self.render(name, scheme: scheme), scheme: scheme)
    }
}
