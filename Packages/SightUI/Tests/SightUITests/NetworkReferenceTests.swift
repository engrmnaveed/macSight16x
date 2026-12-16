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

    static func render(_ name: String, scheme: ColorScheme) throws -> CGImage {
        let ledger = name == "network-1x-kinds" ? kinds : NetworkSamples.ledger
        let size = name.hasSuffix("-minimum") ? NetworkPreviewContent.minimum : NetworkPreviewContent.first
        return try WindowCheck.image(
            of: NetworkPreviewContent.content(.ledger(ledger), size: name == "network-1x-kinds" ? tall : size),
            scheme: scheme,
            increasedContrast: name.hasSuffix("-contrast")
        )
    }

    /// The first window's width and a height that holds every row of the kinds card.
    static let tall = CGSize(width: NetworkPreviewContent.first.width, height: 820)

    nonisolated static let names = ["network-1x", "network-1x-contrast", "network-1x-minimum", "network-1x-kinds"]

    @Test(
        .enabled(if: ReferenceImages.runs, Comment(rawValue: ReferenceImages.skipReason)),
        arguments: names, [ColorScheme.light, .dark]
    )
    func `the view still draws its reference`(name: String, scheme: ColorScheme) throws {
        try ReferenceImages.check(name, image: Self.render(name, scheme: scheme), scheme: scheme)
    }
}
