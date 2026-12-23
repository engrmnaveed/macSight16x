// SPDX-License-Identifier: Apache-2.0

import SwiftUI

extension EnvironmentValues {
    /// Whether the Network page scrolls. It does in the app; previews and frame checks turn it off, since a region
    /// that scrolls draws nothing into an image (views.md §5.1).
    @Entry var networkPageScrolls = true
}

/// The Network section's content at 1× (B9; views.md §15): the destinations card in the content's insets, scrolling
/// with the window, or F4's Unavailable state. Until the pieces that follow add the summary sentence, the fold and the
/// other states of F4, it is no more than these; before the feed's first page it is the empty content area, as System's
/// and Activity's are, which says nothing that could be taken for data.
public struct NetworkPageView: View {
    private let page: NetworkPage?

    @Environment(\.networkPageScrolls) private var scrolls

    /// Makes the content from the feed's page, or `nil` before its first.
    public init(page: NetworkPage?) {
        self.page = page
    }

    public var body: some View {
        switch page {
        case .none:
            SectionPlaceholder()
        case let .unavailable(words):
            NetworkUnavailableView(words: words)
        case let .ledger(ledger):
            if scrolls {
                ScrollView(.vertical) {
                    card(ledger)
                }
                .scrollBounceBehavior(.basedOnSize)
            } else {
                card(ledger)
            }
        }
    }

    private func card(_ ledger: NetworkLedger) -> some View {
        NetworkLedgerView(ledger)
            .padding(NetworkLayout.pageInsets)
            .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}
