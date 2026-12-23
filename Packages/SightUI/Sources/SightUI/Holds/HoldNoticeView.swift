// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// What the hold prompt's panel says in place of a hold that has ended (`SightExplain`'s `HoldNotice`; views.md
/// §12.13): one text in `body`, for a few seconds, with nothing to press. No frame draws it.
public struct HoldNoticeView: View {
    private let words: ActivityCellText

    /// Draws a notice's words, made in `body`.
    public init(_ words: ActivityCellText) {
        self.words = words
    }

    public var body: some View {
        HoldWords(words, in: .body)
            .sightType(.body)
            .foregroundStyle(SightColor.ink)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(words.spoken)
            .frameProbe("notice")
            .padding(HoldLayout.side)
            .modifier(HoldChrome())
    }
}
