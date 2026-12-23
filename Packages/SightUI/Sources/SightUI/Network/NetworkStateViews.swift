// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// F4's Unavailable state: the page's sentence in `heading` and `ink`, and under it its detail, where it has one, in
/// `body` and `ink-2`, centred in the content area (`.empty`). One element for VoiceOver.
///
/// It draws no "Turn on": there is nothing to turn on until network visibility can be, and a button that does nothing
/// would say that there is.
struct NetworkUnavailableView: View {
    let words: NetworkUnavailable

    var body: some View {
        VStack(spacing: SightSpacing.space2) {
            Text(verbatim: words.title)
                .sightType(.heading)
                .foregroundStyle(SightColor.ink)
                .multilineTextAlignment(.center)
                .frameProbe("unavailable.title")
            if let detail = words.detail {
                Text(verbatim: detail)
                    .sightType(.body)
                    .foregroundStyle(SightColor.ink2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: NetworkLayout.unavailableDetailWidth)
                    .frameProbe("unavailable.detail")
            }
        }
        .padding(SightSpacing.space8)
        .accessibilityElement(children: .ignore)
        .spoken(NetworkSpoken.unavailable(words))
        .frameProbe("unavailable")
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
