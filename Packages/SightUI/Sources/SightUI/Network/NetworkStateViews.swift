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
        NetworkCentered(title: words.title, detail: words.detail, notes: [], probe: "unavailable")
            .accessibilityElement(children: .ignore)
            .spoken(NetworkSpoken.unavailable(words))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// F4's Empty state: "Nothing yet." and its line, in the middle of the content area, or, where a connection may have
/// been missed, that Sight has seen nothing, with a line for each thing it may have missed. One element for VoiceOver.
/// While this Mac is offline the banner stands at the top, as over a list.
///
/// No action: destinations appear by themselves.
struct NetworkEmptyView: View {
    let words: NetworkEmpty

    var body: some View {
        VStack(spacing: 0) {
            if words.isOffline {
                NetworkOfflineBanner()
                    .padding(NetworkLayout.pageInsets)
            }
            NetworkCentered(
                title: words.title, detail: words.detail, notes: words.notes, covers: words.covers, probe: "empty"
            )
            .accessibilityElement(children: .ignore)
            .spoken(NetworkSpoken.empty(words))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// The words of a page with no card, centred (`.empty`): `space-8` around them, `space-2` between them, the detail and
/// the notes at most as wide as F4's detail.
private struct NetworkCentered: View {
    let title: String
    let detail: String?
    let notes: [String]
    var covers: ProcessList.Scope?
    let probe: String

    var body: some View {
        VStack(spacing: SightSpacing.space2) {
            Text(verbatim: title)
                .sightType(.heading)
                .foregroundStyle(SightColor.ink)
                .multilineTextAlignment(.center)
                .frameProbe("\(probe).title")
            if let detail {
                Text(verbatim: detail)
                    .sightType(.body)
                    .foregroundStyle(SightColor.ink2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: NetworkLayout.stateTextWidth)
                    .frameProbe("\(probe).detail")
            }
            NetworkNotes(notes: notes, isCentered: true)
                .frame(maxWidth: NetworkLayout.stateTextWidth)
            if let covers {
                NetworkCovers(scope: covers)
            }
        }
        .padding(SightSpacing.space8)
        .frameProbe(probe)
    }
}
